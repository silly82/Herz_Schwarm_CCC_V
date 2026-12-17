#include "../SwarmRadio.h"
#include <cassert>
#include <cstdio>
#include <vector>

static uint32_t seed = 12345;
static uint32_t draw() {
    seed = seed * 1664525u + 1013904223u;
    return seed;
}

// Gemeinsamer Start ohne vorgegebene Nachbarzahlen. Nachrichten erreichen alle
// Empfänger im nächsten Frame. Deterministischer Verlust, kein Kanalmodell.
static void coldStart(unsigned size, unsigned loss) {
    struct Node {
        BadgeNeighbors table;
        SyncSchedule timer;
        unsigned count = 0;
    };
    std::vector<Node> nodes(size);
    std::vector<unsigned> senders;
    unsigned delivered = 0, attempts = 0, peak = 0;
    const unsigned expected = size > 128 ? 128 : size - 1;
    for (uint32_t now = 0; now < 19000; now += 20) {
        const unsigned active = now < 11000 ? size : 2;
        senders.clear();
        for (unsigned i = 0; i < active; ++i) {
            auto &n = nodes[i];
            float signal;
            n.count = n.table.snapshot(now, signal);
            assert(n.count <= expected);
            if (n.timer.due(now, n.count, false, draw)) senders.push_back(i);
            if (now == 10000 && !loss) assert(n.count == expected);
            if (now == 10000 && loss && size >= 100) assert(n.timer.intervalMs() == 1000);
            if (now == 18980) assert(n.count == 1 && n.timer.intervalMs() == 50);
        }
        if (now < 11000 && senders.size() > peak) peak = senders.size();
        for (unsigned i : senders) {
            uint8_t mac[6]{2, 0, 0, 0, uint8_t(i >> 8), uint8_t(i)};
            for (unsigned j = 0; j < active; ++j) {
                if (i == j) continue;
                ++attempts;
                if ((draw() >> 8) % 100 < loss) continue;
                ++delivered;
                nodes[j].table.observe(now, mac, -60, true, 1, 10, 0, 0);
            }
        }
    }
    if (size >= 500) assert(peak <= size / 10);
    std::printf("start %u -> 2: drop %.1f%%, peak %u sends/20ms, recovered 20Hz\n",
                size, 100.0 * (attempts - delivered) / attempts, peak);
}

int main() {
    for (unsigned size : {12u, 100u, 500u, 1000u}) {
        coldStart(size, 0);
        coldStart(size, 30);
    }
    const unsigned thresholds[] = {0, 5, 6, 15, 16, 30, 31, 60, 61, 128};
    const unsigned periods[] = {50, 50, 100, 100, 200, 200, 500, 500, 1000, 1000};
    for (unsigned i = 0; i < 10; ++i)
        assert(SyncSchedule::interval(thresholds[i]) == periods[i]);

    SyncSchedule clock;
    const uint32_t t = 0xfffffff0u;
    assert(clock.due(t, 61, true, draw));
    assert(!clock.due(t + 20, 61, false, draw));
    assert(clock.due(t + 40, 61, true, draw));
    clock.due(t + 2020, 5, false, draw);
    assert(clock.intervalMs() == 1000);
    clock.due(t + 2040, 5, false, draw);
    assert(clock.intervalMs() == 50);
    assert(clock.due(t + 5000, 5, false, draw));
    assert(!clock.due(t + 5020, 5, false, draw));

    BadgeNeighbors peers;
    uint8_t mac[6]{};
    float strongest;
    for (unsigned i = 0; i < 128; ++i) {
        mac[5] = i;
        assert(peers.observe(t, mac, -80, true, 1, 9, 0, 0));
    }
    mac[5] = 128;
    assert(!peers.observe(t, mac, -79, true, 1, 9, 0, 0));
    assert(peers.observe(t + 16, mac, -42, false, 0, 0, 0, 0));
    assert(peers.snapshot(0, strongest) == 128 && strongest == -42);
    assert(!peers.entries[0].ver_known);
    assert(peers.observe(50, mac, -52, true, 1, 10, 0, 0));
    assert(peers.snapshot(50, strongest) == 128 && strongest == -44);
    assert(peers.snapshot(4050, strongest) == 1);
    assert(peers.snapshot(4051, strongest) == 0 && strongest == -95);

    // Nach dem Leeren neu aufbauen. Eine Lücke darf keinen späteren
    // Treffer verdecken, auch wenn der letzte Platz inzwischen abläuft.
    for (unsigned i = 0; i < 3; ++i) {
        mac[5] = i;
        assert(peers.observe(5000, mac, -70, false, 0, 0, 0, 0));
    }
    mac[5] = 1;
    assert(peers.observe(6000, mac, -70, false, 0, 0, 0, 0));
    assert(peers.snapshot(9001, strongest) == 1);
    assert(peers.observe(9010, mac, -70, false, 0, 0, 0, 0));
    assert(peers.snapshot(9010, strongest) == 1);
    for (unsigned i = 2; i <= BadgeNeighbors::capacity; ++i) {
        mac[5] = i;
        assert(peers.observe(9020, mac, -80, false, 0, 0, 0, 0));
    }
    assert(peers.snapshot(9020, strongest) == BadgeNeighbors::capacity && strongest == -70);

    // Über eine Minute nach dem Hochlauf, alle Geräte kennen ihre lokale Dichte.
    // Gemessen werden Sendetermine, nicht Empfang oder Kollisionen.
    const unsigned sizes[] = {2, 12, 17, 25, 32, 50, 100, 250, 500, 1000};
    for (unsigned size : sizes) {
        const unsigned visible = size > 128 ? 128 : size - 1;
        unsigned packets = 0;
        for (unsigned i = 0; i < size; ++i) {
            SyncSchedule radio;
            unsigned prev = 0;
            for (unsigned ms = 0; ms < 62000; ms += 20) {
                if (!radio.due(ms, visible, false, draw)) continue;
                assert(ms - prev <= 1220);
                prev = ms;
                if (ms >= 2000) ++packets;
            }
        }
        unsigned expected = size * 60000 / SyncSchedule::interval(visible);
        assert(packets + size >= expected && packets <= expected + size);
        std::printf("%4u badges: %7.2f sync/s, previous %u/s\n", size, packets / 60.0, size * 20);
    }
}
