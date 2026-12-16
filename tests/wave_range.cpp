#include "../WaveRange.h"
#include <cassert>
int main() {
    using namespace WaveRange;
    for (uint8_t profile = 1; profile <= 5; ++profile) {
        assert(decode(marker + profile, true, 0) == profile);
        assert(decode(999, false, profile) == profile);
        assert(distance(-120, profile) == 1);
        assert(distance(-10, profile) == 0);
        for (int r = -119; r < -10; ++r) {
            assert(distance(r, profile) <= distance(r - 1, profile));
            if (profile > 1) assert(distance(r, profile) <= distance(r, profile - 1));
        }
    }
    assert(decode(12345, true, 0) == 0);
    assert(decode(marker + 6, true, 0) == 0);
    assert(decode(marker + 4, false, 0) == 0);
    assert(distance(-45, 1) == 0.5f);
    assert(distance(-70, 3) == 0.5f);
    assert(distance(-85, 5) == 0.5f);
    for (int r = -95; r <= -45; ++r)
        assert(distance(r, 0) == 1.0f - (r + 95.0f) / 50.0f);
}
