#pragma once
#include <stdint.h>
#include <stdio.h>
#include <string.h>

// Aufrufer schützt den Speicher mit peerMux. Nur der loop-Task serialisiert.
struct PeerEntry {
    uint32_t lastSeen, taps, tapsSent;
    uint8_t mac[6];
    int8_t rssi;
    uint8_t ver_major, ver_minor, ver_rel, ver_dbg;
    bool ver_known, direct;
};

class StationPeers {
public:
    static constexpr unsigned capacity = 512;
    static constexpr uint32_t timeout = 4000;
    PeerEntry entries[capacity]{};
    unsigned used = 0;
    uint32_t rejected = 0;

    int find(const uint8_t *mac) const {
        for (unsigned link = heads[bucket(mac)]; link; link = next[link - 1])
            if (!memcmp(entries[link - 1].mac, mac, 6)) return int(link - 1);
        return -1;
    }

    static bool active(const PeerEntry &p, uint32_t now) {
        return p.direct && now - p.lastSeen <= timeout;
    }

    int acquire(const uint8_t *mac, uint32_t now) {
        int known = find(mac);
        if (known >= 0) return known;
        unsigned slot = used;
        if (used < capacity) {
            ++used;
        } else {
            // Nur bei voller Tabelle suchen. Aktive Badges niemals verdrängen.
            for (unsigned k = 0; k < capacity; ++k) {
                unsigned i = (cursor + k) % capacity;
                if (!active(entries[i], now)) {
                    slot = i;
                    cursor = (i + 1) % capacity;
                    break;
                }
            }
            if (slot == capacity) {
                ++rejected;
                return -1;
            }
            uint16_t *link = &heads[bucket(entries[slot].mac)];
            while (*link != slot + 1) link = &next[*link - 1];
            *link = next[slot];
        }
        entries[slot] = {};
        memcpy(entries[slot].mac, mac, 6);
        auto &head = heads[bucket(mac)];
        next[slot] = head;
        head = uint16_t(slot + 1);
        return int(slot);
    }

    void expire(uint32_t now) {
        for (unsigned i = 0; i < used; ++i)
            if (!active(entries[i], now)) entries[i].direct = false;
    }

    unsigned snapshot(PeerEntry *out, uint32_t now) const {
        unsigned n = 0;
        for (unsigned i = 0; i < used; ++i)
            if (active(entries[i], now)) out[n++] = entries[i];
        return n;
    }

private:
    // Verkettete Buckets. Null ist das Ende, alle Indizes sind um eins erhöht.
    uint16_t heads[capacity]{}, next[capacity]{};
    unsigned cursor = 0;
    static unsigned bucket(const uint8_t *mac) {
        uint32_t hash = 2166136261u;
        for (unsigned i = 0; i < 6; ++i) hash = (hash ^ mac[i]) * 16777619u;
        return hash % capacity;
    }
};

struct StationPage {
    unsigned first, end, page, pages;
    static StationPage select(unsigned n, unsigned requested) {
        constexpr unsigned rows = 32;
        if (!requested) return {0, n, 0, 1};
        unsigned pages = n ? (n + rows - 1) / rows : 1;
        unsigned page = requested > pages ? pages : requested;
        unsigned end = page * rows;
        return {(page - 1) * rows, end < n ? end : n, page, pages};
    }
};

// Ein stabiler Snapshot für HTTP und MQTT. Erst Länge bestimmen, dann mit
// identischen Daten schreiben. Kein zusammenhängender 50-kB-JSON-Puffer.
struct StationReport {
    PeerEntry rows[StationPeers::capacity];
    uint32_t now, rejected;
    unsigned n;
    char prefix[320];
    char buffer[1200];

    bool prepare(StationPage page, const char *version, bool wave, bool otaDefault,
                 bool enabled, bool connected) {
        int best = -128;
        for (unsigned i = 0; i < n; ++i) if (rows[i].rssi > best) best = rows[i].rssi;
        int len = snprintf(prefix, sizeof(prefix),
            "{\"station\":\"%s\",\"wave\":%s,\"ota_default\":%s,\"mqtt\":{\"enabled\":%s,\"connected\":%s},"
            "\"n\":%u,\"capacity\":%u,\"rejected\":%lu,\"page\":%u,\"pages\":%u,\"best_rssi\":%d,\"peers\":[",
            version, wave ? "true" : "false", otaDefault ? "true" : "false",
            enabled ? "true" : "false", connected ? "true" : "false", n,
            StationPeers::capacity, (unsigned long)rejected, page.page, page.pages, best);
        return len > 0 && size_t(len) < sizeof(prefix);
    }

    template<class Sink>
    bool write(StationPage page, bool compact, Sink sink) {
        size_t pos = 0;
        auto append = [&](const char *data, size_t len) {
            if (len > sizeof(buffer)) return false;
            if (pos + len > sizeof(buffer)) {
                if (!sink(buffer, pos)) return false;
                pos = 0;
            }
            memcpy(buffer + pos, data, len);
            pos += len;
            return true;
        };
        char row[144];
        if (compact) {
            int len = snprintf(row, sizeof(row), "{\"n\":%u,\"peers\":[", n);
            if (len < 0 || size_t(len) >= sizeof(row) || !append(row, len)) return false;
        } else if (!append(prefix, strlen(prefix))) return false;
        for (unsigned i = page.first; i < page.end; ++i) {
            const PeerEntry &p = rows[i];
            const uint8_t *m = p.mac;
            int len = snprintf(row, sizeof(row),
                "%s{\"mac\":\"%02X:%02X:%02X:%02X:%02X:%02X\",\"rssi\":%d",
                i == page.first ? "" : ",", m[0], m[1], m[2], m[3], m[4], m[5], p.rssi);
            if (len < 0 || size_t(len) >= sizeof(row)) return false;
            if (!compact) {
                char fw[32] = "null";
                if (p.ver_known) {
                    if (p.ver_dbg)
                        snprintf(fw, sizeof(fw), "\"%u.%u.%u+debug.%02u\"",
                                 p.ver_major, p.ver_minor, p.ver_rel, p.ver_dbg);
                    else
                        snprintf(fw, sizeof(fw), "\"%u.%u.%u\"", p.ver_major, p.ver_minor, p.ver_rel);
                }
                int extra = snprintf(row + len, sizeof(row) - len,
                    ",\"fw\":%s,\"age_ms\":%lu,\"taps\":%lu", fw,
                    (unsigned long)(now - p.lastSeen), (unsigned long)p.taps);
                if (extra < 0 || size_t(extra) >= sizeof(row) - len) return false;
                len += extra;
            }
            if (!append(row, len) || !append("}", 1)) return false;
        }
        return append("]}", 2) && sink(buffer, pos);
    }

    size_t length(StationPage page, bool compact) {
        size_t bytes = 0;
        bool ok = write(page, compact, [&](const char *, size_t nbytes) {
            bytes += nbytes;
            return true;
        });
        return ok ? bytes : 0;
    }
};
