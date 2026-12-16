#include "../ControllerTimeout.h"
#include <cassert>

int main() {
    ControllerTimeout c;
    assert(c.rotate && c.interval == 60000);
    assert(!c.expire(59999));
    assert(c.expire(60000));
    assert(!c.expire(60001)); // one transition only
    assert(c.blockRelay(SYNC_MODE_WAVE, 123456));
    assert(c.blockRelay(SYNC_MODE_BEAT, 123456));
    assert(c.blockRelay(SYNC_MODE_VIRUS, MORSE_VIRUS_ID_MAX + 1));
    assert(!c.blockRelay(SYNC_MODE_VIRUS, 42));
    assert(!c.blockRelay(SYNC_MODE_TAP, 1));
    assert(!c.blockRelay(0, 1));
    assert(!c.configure(61000, 5) && !c.configure(61000, 61));
    assert(c.offline);
    assert(c.configure(62000, 0x86));
    assert(!c.rotate && !c.offline && c.interval == 30000);
    for (unsigned now = 72000; now <= 132000; now += 10000) {
        assert(!c.expire(now));
        assert(c.configure(now, 0x86));
    }
    assert(!c.expire(161999) && c.expire(162000) && c.rotate);
    c.contact(162001);
    assert(!c.blockRelay(SYNC_MODE_WAVE, 123457));
    const uint32_t start = 0xfffffff0U;
    assert(c.configure(start, 60));
    assert(!c.expire(start + 299999U));
    assert(c.expire(start + 300000U));
}
