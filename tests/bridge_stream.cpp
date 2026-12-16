#include "../herz_schwarm_nerves/firmware/esp32_bridge/PeerStream.h"
#include <cassert>

int main() {
    PeerStream stream;
    char out[256];
    const uint32_t start = UINT32_MAX - 1000;
    for (int compact = 0; compact <= 1; ++compact) {
        stream.begin(UINT32_MAX, compact, start);
        for (int i = 0; i <= 512; ++i) {
            uint8_t mac[] = {0xAA,0,0,0,uint8_t(i >> 8),uint8_t(i)};
            uint8_t ver[] = {255,255,255,99};
            assert(stream.add(mac,-128,ver,true,start-5000) == (i < 512));
        }
        int lines = 0;
        for (unsigned ms = 0; ms <= 5000; ++ms) {
            if (!stream.line(start+ms, out)) continue;
            assert(strlen(out) < sizeof(out));
            if (compact) puts(out);
            ++lines;
            if (!stream.busy()) {
                assert(ms == (compact ? 2560u : 4096u));
                assert(strstr(out, "peers"));
            }
        }
        assert(lines == (compact ? 129 : 513));
    }
    stream.begin(1,true,0);
    stream.cancel();
    assert(!stream.line(1,out));
}
