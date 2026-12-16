// Host-Test mit dem Produktionscode. Kein Modell der Funkreichweite.
#include "../Herz_Schwarm_BaseStation/WaveState.h"
#include "../TapRelay.h"
#include <cassert>
#include <cstdio>

int main() {
    WaveState wave;
    wave.observe(4, 101);
    wave.observe(4, 102);
    wave.observe(10, 101);
    assert(wave.running && wave.lastId == 102);
    wave.observe(12, 103);
    wave.observe(4, 102);
    assert(!wave.running);
    wave.observe(4, 104);
    wave.observe(12, 103);
    wave.observe(5, 105);
    assert(wave.running);
    wave.observe(7, 106);
    wave.observe(4, 104);
    assert(!wave.running);
    wave.observe(4, 107);
    wave.observe(10, 0);
    assert(!wave.running);

    SyncPacket request{}, reply{};
    request.mode = 10;
    request.virusID = 42;
    reply.mode = 4;
    assert(!matchesEffectAck(request, &reply, 42));
    assert(!matchesEffectAck(request, nullptr, 42));
    reply.mode = 10;
    assert(matchesEffectAck(request, &reply, 42));
    assert(!matchesEffectAck(request, &reply, 43));
    request.virusID = 0;
    assert(matchesEffectAck(request, &reply, 43));
    reply.mode = 0;
    assert(!matchesEffectAck(request, &reply, 0));

    // Ein Relay, alle Sender gleichzeitig. Erste Sendung je Burst geht verloren.
    const unsigned sizes[] = {2, 12, 17, 25, 50, 100};
    for (unsigned size : sizes) {
        TapRelay relay;
        bool received[100]{};
        unsigned accepted = 0, delivered = 0, packets = 0;
        for (unsigned i = 0; i < size; ++i) {
            uint8_t mac[6]{};
            mac[5] = static_cast<uint8_t>(i);
            if (relay.enqueue(mac, i + 1)) ++accepted;
        }
        for (uint32_t now = 0; now < 30000; now += 20) {
            uint8_t mac[6]{};
            uint32_t count = 0;
            if (!relay.take(now, mac, count) || packets++ % 3 == 0) continue;
            assert(mac[5] < size && count == unsigned(mac[5]) + 1);
            if (!received[mac[5]]) {
                assert(now == delivered * 1120 + 60);
                ++delivered;
            }
            received[mac[5]] = true;
        }
        assert(accepted == (size < 25 ? size : 25) && delivered == accepted);
        std::printf("%u senders, %u delivered, %u need retry\n", size, delivered, size - accepted);
    }
}
