#pragma once
#include <stdint.h>
#include <stdio.h>
#include <string.h>

// Statischer Schnappschuss. Pro loop-Aufruf höchstens eine Zeile.
class PeerStream {
    struct Row {
        uint32_t seen;
        uint8_t mac[6], ver[4];
        int8_t rssi;
        bool known;
    };
public:
    static constexpr int capacity = 512;
private:
    Row rows[capacity]{};
    unsigned count = 0, pos = 0;
    uint32_t seq = 0, next = 0, started = 0;
    bool compact = false, active = false;
public:
    void begin(uint32_t number, bool packed, uint32_t now) {
        seq = number;
        compact = packed;
        active = true;
        count = pos = 0;
        started = next = now;
    }
    bool busy() const { return active; }
    void cancel() { active = false; }
    bool add(const uint8_t *mac, int8_t signal, const uint8_t *version, bool known, uint32_t seen) {
        if (count >= capacity) return false;
        Row &r = rows[count++];
        memcpy(r.mac, mac, 6);
        memcpy(r.ver, version, 4);
        r.seen = seen;
        r.rssi = signal;
        r.known = known;
        return true;
    }

    bool line(uint32_t now, char (&out)[256]) {
        if (!active || int32_t(now - next) < 0) return false;
        if (now - started > 10000) { cancel(); return false; }
        if (pos == count) {
            cancel();
            snprintf(out, 256, "{\"evt\":\"peers\",\"seq\":%lu,\"n\":%u%s}",
                     (unsigned long)seq, count, compact ? ",\"batch\":1" : "");
            return true;
        }
        unsigned offset = 0;
        if (compact)
            offset = snprintf(out, 256, "{\"evt\":\"peer_batch\",\"seq\":%lu,\"at\":%u,\"rows\":[",
                              (unsigned long)seq, pos);
        for (unsigned i = 0; i < (compact ? 4u : 1u) && pos < count; ++i, ++pos) {
            const Row &r = rows[pos];
            const auto *m = r.mac;
            char fw[12] = "?";
            if (r.known) snprintf(fw, sizeof(fw), "%u.%u.%u", r.ver[0], r.ver[1], r.ver[2]);
            unsigned debug = r.known ? r.ver[3] : 0;
            unsigned long age = now - r.seen;
            int bytes;
            if (compact) {
                bytes = snprintf(out + offset, 256 - offset,
                    "%s[\"%02X%02X%02X%02X%02X%02X\",%d,\"%s\",%u,%lu]",
                    i ? "," : "", m[0], m[1], m[2], m[3], m[4], m[5], r.rssi, fw, debug, age);
            } else {
                bytes = snprintf(out, 256,
                    "{\"evt\":\"peer\",\"mac\":\"%02X:%02X:%02X:%02X:%02X:%02X\",\"rssi\":%d,\"fw\":\"%s\",\"debug\":%u,\"age\":%lu}",
                    m[0], m[1], m[2], m[3], m[4], m[5], r.rssi, fw, debug, age);
            }
            if (bytes < 0 || offset + unsigned(bytes) + 3 >= 256) {
                cancel();
                return false;
            }
            offset += unsigned(bytes);
        }
        if (compact) memcpy(out + offset, "]}", 3);
        next = now + (compact ? 20 : 8);
        return true;
    }
};
