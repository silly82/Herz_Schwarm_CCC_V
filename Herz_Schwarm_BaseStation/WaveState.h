#pragma once
#include "SwarmProtocol.h"

// Nur beobachtete Zustände. Eine Funkmeldung ist keine Bestätigung aller Badges.
class WaveState {
    struct Event { uint8_t mode; uint32_t id; };
    Event seen[16]{};
    unsigned next = 0;
public:
    bool running = false;
    uint32_t lastId = 0;
    void observe(uint8_t mode, uint32_t id) {
        const bool visual = mode >= SYNC_MODE_VIRUS && mode <= SYNC_MODE_STROBE && mode != SYNC_MODE_BEAT;
        const bool stop = mode == SYNC_MODE_WAVE_STOP;
        if (!visual && !stop && mode != SYNC_MODE_STOP_ALL) return;
        if (visual && !id) return;
        if (stop) {
            if (!id || id == lastId) running = false;
            if (!id) id = lastId;
            mode = SYNC_MODE_WAVE;  // auch unbekannte gestoppte Wellen sperren
        }
        if (id) {
            for (const auto &e : seen) if (e.mode == mode && e.id == id) return;
            seen[next] = {mode, id};
            next = (next + 1) % 16;
        }
        if (!stop) {
            running = mode == SYNC_MODE_WAVE;
            if (running) lastId = id;
        }
    }
};
