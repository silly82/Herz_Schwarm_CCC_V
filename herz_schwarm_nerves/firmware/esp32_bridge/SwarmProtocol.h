#pragma once
#include <stdint.h>
#include <stddef.h>

// Quelle im Badge-Hauptordner. Kopien mit python scripts/check_release.py --sync aktualisieren.
// Funkformat 1 bleibt kompatibel mit der bisherigen 17-Byte-Struktur.
#define SWARM_PROTOCOL_VERSION 1
#define OTA_PACKET_LEN 54
#define SYNC_PACKET_LEGACY_LEN 13
#define MAGIC_ID    0x421337CC
#define SYNC_MODE_VIRUS    1  // weißer Blitz (wie Morse -.-.) — Zyklus 3 s
#define SYNC_MODE_RAINBOW  2  // Singularity-Regenbogen
#define SYNC_MODE_PRIME    3  // Primzahl-Puls + Sparkles
#define SYNC_MODE_WAVE     4  // Welle: ripple von Basisstation nach RSSI-Distanz
#define SYNC_MODE_BEAT     5  // Beat-Sync Puls (manuell oder BPM)
#define SYNC_MODE_ZONE     6  // RSSI-Zonen-Farben
#define SYNC_MODE_AMBIENT  7  // Feste Farbe (alle LEDs)
#define SYNC_MODE_STROBE   8  // Strobe-Blitz
#define SYNC_MODE_IDENTIFY 9  // "Badge finden": nur das Badge mit der Ziel-MAC blinkt grün
#define SYNC_MODE_WAVE_STOP 10 // Welle manuell stoppen (Welle läuft sonst endlos im 4-s-Zyklus)
#define SYNC_MODE_TAP      11 // Tap-Counter: virusID = Zählerstand (monoton, 32 Bit); weitergeleitet + 6 Byte Ursprungs-MAC
#define SYNC_MODE_STOP_ALL 12 // „Alle stoppen“: räumt alle Effekte außer Identify ab; virusID = Kennung des Stopps (jeder Stopp wirkt je Badge genau einmal; 0 = alte Sender ohne Kennung); begrenzt weitergeleitet
#define MORSE_VIRUS_ID_MAX 99999UL
#define SYNC_MODE_OTA      13
#define TAP_FWD_PACKET_LEN (sizeof(SyncPacket) + 6)

#pragma pack(push, 1)
struct SyncPacket {
    uint32_t magic_id;
    uint32_t beatCounter;
    uint32_t virusID;
    uint8_t  mode;
    uint8_t  ver_major;
    uint8_t  ver_minor;
    uint8_t  ver_rel;
    uint8_t  ver_dbg;
};
#pragma pack(pop)
static_assert(sizeof(SyncPacket) == 17 && offsetof(SyncPacket, mode) == 12 &&
              offsetof(SyncPacket, ver_major) == 13, "SyncPacket wire format changed");
static_assert(TAP_FWD_PACKET_LEN == 23, "Tap wire format changed");

// Legacy-ACKs ohne Modus können Wellenstart und -stopp nicht unterscheiden.
inline bool matchesEffectAck(const SyncPacket &pending, const SyncPacket *reply, uint32_t id) {
    if (!reply) return pending.mode != SYNC_MODE_WAVE_STOP && id == pending.virusID;
    if (reply->mode != pending.mode || reply->mode == SYNC_MODE_TAP) return false;
    return id == pending.virusID || (pending.mode == SYNC_MODE_WAVE_STOP && !pending.virusID);
}
