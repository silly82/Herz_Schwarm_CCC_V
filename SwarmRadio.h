#pragma once
#include <stdint.h>
#include <string.h>

// Die Nachbarzahl ist lokal. Eine Station zählt nicht als Nachbar.
struct PeerTracker {
    uint8_t mac[6];
    bool used;
    bool ver_known;
    uint32_t lastSeen;
    uint8_t ver_major, ver_minor, ver_rel, ver_dbg;
    float rssi;
};

class BadgeNeighbors {
public:
    static constexpr unsigned capacity = 128;
    static constexpr uint32_t timeoutMs = 4000;
    PeerTracker entries[capacity]{};

private:
    // Hinter dem letzten belegten Platz ist der Rest garantiert frei.
    unsigned endIndex = 0;

public:

    // Aufruf im bestehenden stateMux, kein Heap im ESP-NOW-Callback.
    bool observe(uint32_t now, const uint8_t *mac, float rssi, bool hasVersion,
                 uint8_t major, uint8_t minor, uint8_t patch, uint8_t debug) {
        PeerTracker *slot = nullptr, *weakest = nullptr;
        for (unsigned i = 0; i < endIndex; ++i) {
            auto &p = entries[i];
            if (!p.used || now - p.lastSeen > timeoutMs) {
                if (!slot) slot = &p;
            } else if (memcmp(p.mac, mac, 6) == 0) {
                slot = &p;
                break;
            } else if (!weakest || p.rssi < weakest->rssi) {
                weakest = &p;
            }
        }
        if (!slot && endIndex < capacity) slot = &entries[endIndex++];
        if (!slot) {
            // 3 dB Abstand vermeidet ständigen Wechsel bei ähnlicher Signalstärke.
            if (!weakest || rssi < weakest->rssi + 3.0f) return false;
            slot = weakest;
        }
        auto &p = *slot;
        if (!p.used || now - p.lastSeen > timeoutMs || memcmp(p.mac, mac, 6) != 0) {
            memcpy(p.mac, mac, 6);
            p.used = true;
            p.ver_known = false;
            p.rssi = rssi;
        } else {
            // Zeitabhängig statt pro Paket: bei 50 ms wie bisher 0,2.
            const uint32_t gap = now - p.lastSeen;
            const float weight = gap / (200.0f + gap);
            p.rssi += (rssi - p.rssi) * weight;
        }
        p.lastSeen = now;
        if (hasVersion) {
            p.ver_major = major;
            p.ver_minor = minor;
            p.ver_rel = patch;
            p.ver_dbg = debug;
            p.ver_known = true;
        }
        return true;
    }

    unsigned snapshot(uint32_t now, float &strongest) {
        strongest = -95.0f;
        unsigned count = 0;
        for (unsigned i = 0; i < endIndex; ++i) {
            auto &p = entries[i];
            if (!p.used) continue;
            if (now - p.lastSeen > timeoutMs) {
                p.used = false;
                continue;
            }
            ++count;
            if (p.rssi > strongest) strongest = p.rssi;
        }
        while (endIndex && !entries[endIndex - 1].used) --endIndex;
        return count;
    }
};

class SyncSchedule {
    uint32_t deadline = 0, nominal = 0, lastDense = 0;
    uint32_t period = 50;
    bool initialized = false;

public:
    static uint32_t interval(unsigned peers) {
        return peers <= 5 ? 50 : peers <= 15 ? 100 : peers <= 30 ? 200 :
               peers <= 60 ? 500 : 1000;
    }
    uint32_t intervalMs() const { return period; }

    // Zufall nur beim Planen eines Pakets abrufen. Absolute Termine verhindern
    // Drift im 20-ms-Frame-Raster. Nach einer Pause keine Pakete nachholen.
    template<class Random>
    bool due(uint32_t now, unsigned peers, bool changed, Random random32) {
        const uint32_t target = interval(peers);
        if (!initialized) {
            initialized = true;
            period = target;
            lastDense = now;
            nominal = deadline = now + random32() % 500;
        }
        if (target >= period) lastDense = now;
        if (target > period || (target < period && now - lastDense >= 2000)) {
            // Beim Drosseln den bereits verteilten Starttermin beibehalten.
            // Beim Beschleunigen lange Wartezeiten zufällig verkürzen, damit
            // die Gruppe nicht geschlossen im selben Frame sendet.
            if (target < period && int32_t(deadline - now) > int32_t(target)) {
                nominal = deadline = now + random32() % target;
            }
            period = target;
            lastDense = now;
        }
        if (!changed && int32_t(now - deadline) < 0) return false;
        if (changed || int32_t(now - nominal) >= int32_t(period / 2)) nominal = now;
        nominal += period;
        const uint32_t jitter = period / 10;
        deadline = nominal + random32() % (2 * jitter + 1) - jitter;
        return true;
    }
};
