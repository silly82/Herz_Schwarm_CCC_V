#include "../TapRelay.h"
#include <assert.h>

int main() {
    constexpr int limit = TapRelay::capacity;
    TapRelay relay;
    uint8_t id[6]{}, out[6]{};
    uint32_t n = 0, now = 0xfffffff0u;
    assert(!relay.take(now, out, n));
    for (id[5]=0; id[5]<limit; ++id[5]) assert(relay.enqueue(id, 1));
    assert(!relay.enqueue(id, 1));
    id[5]=limit-1;
    assert(relay.enqueue(id, 5));
    assert(relay.enqueue(id, 2));
    for (int i=0; i<=limit; ++i) {
        for (int j=0; j<3; ++j) {
            assert(relay.take(now, out, n));
            assert(out[5]==i && n==(i==limit-1 ? 5u : 1u));
            now += j==2 ? 1000 : 60;
            assert(!relay.take(now-1, out, n));
        }
        if (!i) {
            id[5]=limit;
            assert(relay.enqueue(id, 1));
        }
    }
    assert(!relay.take(now, out, n));
}
