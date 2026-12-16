#pragma once
#include <stdint.h>

namespace WaveRange {
constexpr uint8_t standard = 3;
constexpr uint32_t marker = 0x57415600u; // "WAV" + Stufe im Stationspaket

inline bool valid(uint8_t level) { return level >= 1 && level <= 5; }

inline uint8_t decode(uint32_t counter, bool station, uint8_t extra) {
    if (station) return (counter & 0xffffff00u) == marker && valid(uint8_t(counter))
        ? uint8_t(counter) : 0;
    return valid(extra) ? extra : 0;
}

// Starke Signale im Nahbereich und schwache Signale bei grossen Abständen
// unterscheiden. Kein Ausschluss von Badges ausserhalb des Fensters.
inline float distance(float rssi, uint8_t level) {
    if (!valid(level)) level = standard;
    const float strong[] = {-25, -35, -45, -55, -65};
    const float weak[] = {-65, -80, -95, -100, -105};
    const float a = strong[level - 1], b = weak[level - 1];
    if (rssi >= a) return 0;
    if (rssi <= b) return 1;
    return 1.0f - (rssi - b) / (a - b);
}
}
