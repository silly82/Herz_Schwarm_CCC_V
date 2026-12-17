#pragma once
#include <stdint.h>
#include <stddef.h>
#include <string.h>

namespace Companion {
constexpr char service[] = "f46d2000-8196-4d47-a562-014f83b920a1";
constexpr char info[]    = "f46d2001-8196-4d47-a562-014f83b920a1";
constexpr char session[] = "f46d2002-8196-4d47-a562-014f83b920a1";
constexpr char control[] = "f46d2003-8196-4d47-a562-014f83b920a1";
constexpr char state[]   = "f46d2004-8196-4d47-a562-014f83b920a1";
enum Phase : uint8_t { Off, Advertising, Connecting, Verify, Active };
enum Result : uint8_t { Ok, Locked, Invalid, SlowDown, Conflict };
enum Action { Normal, Open, Confirm, Cancel, Consume };

inline Action button(Phase phase, uint32_t duration) {
    if (duration >= 3000) return phase == Off ? Open : Cancel;
    if (phase == Verify && duration <= 250) return Confirm;
    return phase == Off || phase == Active ? Normal : Consume;
}

struct Settings {
    uint8_t limit = 100;
    bool fixed = false;
    bool custom = false;
    uint8_t rgb[3] = {};
    uint8_t cap(uint8_t group) const { return limit < group ? limit : group; }
};

struct Link {
    Phase phase = Off;
    Settings prefs;
    uint32_t since = 0, lastWrite = 0, findAt = 0;
    uint16_t pattern = 0;
    bool finding = false;
    uint8_t previous[6] = {}, size = 0, sequence = 0, result = Locked;

    void close() {
        phase = Off;
        finding = false;
        pattern = size = sequence = 0;
        result = Locked;
    }
    void open(uint32_t now) {
        close();
        phase = Advertising;
        since = now;
    }
    bool expired(uint32_t now) const {
        return phase != Off && now - since >= (phase == Active ? 120000U : 60000U);
    }
    bool confirm(uint32_t now) {
        if (phase != Verify || expired(now)) return false;
        phase = Active;
        since = now;
        return true;
    }
    Result apply(const uint8_t *p, size_t n, bool encrypted, uint32_t now) {
        if (!encrypted || phase != Active || expired(now)) return Locked;
        if (n < 3 || n > sizeof previous || p[0] != 1) return Invalid;
        if (size && previous[1] == p[1])
            return n == size && !memcmp(p, previous, n) ? Ok : Conflict;
        if (size && now - lastWrite < 200) return SlowDown;
        switch (p[2]) {
            case 0x10:
                if (n != 4 || p[3] < 5 || p[3] > 100 || p[3] % 5) return Invalid;
                prefs.limit = p[3];
                break;
            case 0x11:
                if (n != 4 || p[3] > 1) return Invalid;
                prefs.fixed = p[3];
                break;
            case 0x12:
                if (n != 6) return Invalid;
                memcpy(prefs.rgb, p + 3, 3);
                prefs.custom = true;
                break;
            case 0x13:
                if (n != 3) return Invalid;
                finding = true;
                findAt = now;
                break;
            case 0x14:
                if (n != 3) return Invalid;
                prefs = Settings{};
                finding = false;
                break;
            default: return Invalid;
        }
        memcpy(previous, p, n);
        size = (uint8_t)n;
        since = lastWrite = now;
        return Ok;
    }
};
}
