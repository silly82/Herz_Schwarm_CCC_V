#include "../CompanionProtocol.h"
#include <cassert>

int main() {
    using namespace Companion;
    assert(button(Off, 250) == Normal && button(Off, 2999) == Normal);
    assert(button(Off, 3000) == Open && button(Advertising, 50) == Consume);
    assert(button(Verify, 250) == Confirm && button(Verify, 251) == Consume);
    assert(button(Active, 90) == Normal && button(Active, 3000) == Cancel);
    const uint32_t t = 0xfffff000U;
    Link l;
    uint8_t p[] = {1, 42, 0x10, 30};
    assert(l.apply(p, 4, true, t) == Locked);
    l.open(t);
    assert(!l.confirm(t));
    assert(!l.expired(t + 59999) && l.expired(t + 60000));
    l.phase = Verify;
    assert(!l.confirm(t + 60000));
    l.open(t);
    l.phase = Verify;
    assert(l.apply(p, 4, true, t) == Locked);
    assert(l.confirm(t + 1));
    assert(l.apply(p, 4, false, t + 2) == Locked);
    assert(l.prefs.limit == 100);
    assert(l.apply(p, 4, true, t + 3) == Ok);
    assert(l.prefs.cap(50) == 30 && l.prefs.cap(15) == 15);
    assert(l.apply(p, 4, true, t + 4) == Ok);
    p[3] = 95;
    assert(l.apply(p, 4, true, t + 5) == Conflict);
    ++p[1];
    assert(l.apply(p, 4, true, t + 202) == SlowDown);
    p[3] = 101;
    assert(l.apply(p, 4, true, t + 203) == Invalid);
    for (size_t n = 0; n < 4; ++n) assert(l.apply(p, n, true, t + 203) == Invalid);
    assert(l.prefs.limit == 30);
    const uint8_t rgb[] = {1, 43, 0x12, 255, 51, 136};
    assert(l.apply(rgb, 6, true, t + 203) == Ok);
    assert(l.prefs.custom && l.prefs.rgb[2] == 136);
    const uint8_t fixed[] = {1, 44, 0x11, 1};
    assert(l.apply(fixed, 4, true, t + 403) == Ok && l.prefs.fixed);
    const uint8_t find[] = {1, 45, 0x13};
    assert(l.apply(find, 3, true, t + 603) == Ok && l.finding);
    assert(l.apply(find, 3, true, t + 900) == Ok && l.findAt == t + 603);
    assert(!l.expired(t + 120602));
    assert(l.apply(find, 3, true, t + 120603) == Locked);
    l.close();
    assert(!l.finding && l.prefs.limit == 30);
    l.open(100);
    l.phase = Verify;
    assert(l.confirm(150));
    const uint8_t reset[] = {1, 42, 0x14};
    assert(l.apply(reset, 3, true, 160) == Ok);
    assert(!l.prefs.fixed && !l.prefs.custom && l.prefs.limit == 100);
    for (unsigned op = 0; op < 256; ++op) {
        if (op >= 0x10 && op <= 0x14) continue;
        uint8_t bad[] = {1, 43, uint8_t(op)};
        assert(l.apply(bad, 3, true, 999) == Invalid);
    }
}
