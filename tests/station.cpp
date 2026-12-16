#include "../Herz_Schwarm_BaseStation/StationPeers.h"
#include <cassert>
#include <cstdio>
#include <string>

static StationPeers table;
static StationReport report;

static void emit(unsigned requested, bool compact = false) {
    const auto page = StationPage::select(report.n, requested);
    assert(report.prepare(page, "0.6.0", true, false, true, true));
    const size_t len = report.length(page, compact);
    std::string data;
    assert(report.write(page, compact, [&](const char *buf, size_t n) {
        assert(n > 0 && n <= 1200);
        data.append(buf, n);
        return true;
    }));
    assert(len == data.size());
    puts(data.c_str());
}

int main() {
    const uint32_t start = 0xffffff80u;
    report.now = start + 1000;
    report.n = table.snapshot(report.rows, report.now);
    emit(1);
    uint8_t mac[6] = {2, 0, 0, 0, 0, 0};
    for (unsigned i = 0; i < 512; ++i) {
        mac[4] = i >> 8;
        mac[5] = uint8_t(i);
        int slot = table.acquire(mac, start);
        assert(slot == int(i));
        assert(table.acquire(mac, start) == slot);
        auto &p = table.entries[slot];
        p.taps = UINT32_MAX;
        if (!i) assert(table.snapshot(report.rows, report.now) == 0);
        p.direct = true;
        p.lastSeen = start;
        p.rssi = i == 511 ? -30 : -120;
        p.ver_known = i != 0;
        p.ver_major = p.ver_minor = p.ver_rel = 255;
        p.ver_dbg = i == 1 ? 0 : 99;
        if (i == 32) {
            report.n = table.snapshot(report.rows, report.now);
            emit(99);
        }
    }
    mac[0] = 4;
    assert(table.acquire(mac, report.now) == -1);
    report.rejected = table.rejected;
    report.n = table.snapshot(report.rows, report.now);
    assert(report.n == 512);
    emit(0);
    emit(0, true);
    for (unsigned i = 1; i <= 16; ++i) emit(i);
    assert(!report.write(StationPage::select(512, 0), true,
                         [](const char *, size_t) { return false; }));
    assert(table.snapshot(report.rows, start + 4000) == 512);
    table.expire(start + 4001);
    assert(!table.snapshot(report.rows, start + 4001));
    for (unsigned i = 0; i < 512; ++i) {
        mac[4] = i >> 8;
        mac[5] = uint8_t(i);
        int slot = table.acquire(mac, start + 4002);
        assert(slot >= 0 && table.entries[slot].taps == 0);
        table.entries[slot].direct = true;
        table.entries[slot].lastSeen = start + 4002;
    }
    for (unsigned i = 0; i < 512; ++i) {
        mac[4] = i >> 8;
        mac[5] = uint8_t(i);
        mac[0] = 2;
        assert(table.find(mac) == -1);
        mac[0] = 4;
        assert(table.find(mac) >= 0);
    }
    fprintf(stderr, "table=%zu B, report=%zu B\n", sizeof(table), sizeof(report));
}
