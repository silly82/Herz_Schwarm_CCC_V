#pragma once
#include <stdint.h>
#include "SwarmProtocol.h"

// All accesses on the badge are inside stateMux. Only direct station packets
// may call contact(). A relay cannot extend the controller lifetime.
struct ControllerTimeout {
    uint32_t last = 0;
    uint32_t interval = 60000;
    bool offline = false;
    bool rotate = true;

    void contact(uint32_t now) {
        last = now;
        offline = false;
    }

    // Low 7 bits in 5-second units, high bit forces fixed orientation.
    bool configure(uint32_t now, uint8_t code) {
        const uint8_t units = code & 0x7f;
        if (units < 6 || units > 60) return false;
        interval = uint32_t(units) * 5000U;
        rotate = !(code & 0x80);
        contact(now);
        return true;
    }

    bool expire(uint32_t now) {
        if (offline || uint32_t(now - last) < interval) return false;
        offline = true;
        rotate = true;
        return true;
    }

    bool blockRelay(uint8_t mode, uint32_t id) const {
        return offline && mode >= SYNC_MODE_VIRUS && mode <= SYNC_MODE_STROBE &&
               !(mode == SYNC_MODE_VIRUS && id && id <= MORSE_VIRUS_ID_MAX);
    }
};
