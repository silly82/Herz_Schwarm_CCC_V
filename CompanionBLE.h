#pragma once
#include "CompanionProtocol.h"
#include <NimBLEDevice.h>

namespace Companion {
static Link link;
static portMUX_TYPE mux = portMUX_INITIALIZER_UNLOCKED;
static uint16_t peer = BLE_HS_CONN_HANDLE_NONE;
static NimBLEServer *server = nullptr;
static NimBLECharacteristic *sessionChar, *stateChar;
static uint32_t verifyAt = 0;
static bool initialized = false;
static uint8_t lastSession[3], lastState[11];
static Settings displayPrefs;

// Never call the BLE stack while holding a critical section.
struct Callbacks : NimBLEServerCallbacks, NimBLECharacteristicCallbacks {
    void onConnect(NimBLEServer *s, NimBLEConnInfo &ci) override {
        const uint16_t id = ci.getConnHandle();
        portENTER_CRITICAL(&mux);
        const bool accept = link.phase == Advertising && !link.expired(millis());
        if (accept) {
            peer = id;
            link.phase = Connecting;
        }
        portEXIT_CRITICAL(&mux);
        // Windows initiates pairing before GATT discovery.
        if (!accept) s->disconnect(id);
    }
    void onAuthenticationComplete(NimBLEConnInfo &ci) override {
        const uint16_t code = 0x8001 | (esp_random() & 0x7ffe);
        portENTER_CRITICAL(&mux);
        if (peer == ci.getConnHandle() && link.phase == Connecting && ci.isEncrypted()) {
            link.pattern = code;
            verifyAt = millis();
            link.phase = Verify;
        }
        portEXIT_CRITICAL(&mux);
    }
    void onDisconnect(NimBLEServer *, NimBLEConnInfo &ci, int) override {
        portENTER_CRITICAL(&mux);
        if (peer == ci.getConnHandle()) {
            peer = BLE_HS_CONN_HANDLE_NONE;
            link.close();
        }
        portEXIT_CRITICAL(&mux);
    }
    void onWrite(NimBLECharacteristic *c, NimBLEConnInfo &ci) override {
        auto bytes = c->getValue();
        portENTER_CRITICAL(&mux);
        if (peer == ci.getConnHandle()) {
            link.sequence = bytes.size() >= 2 ? bytes.data()[1] : 0;
            link.result = link.apply(bytes.data(), bytes.size(), ci.isEncrypted(), millis());
        }
        portEXIT_CRITICAL(&mux);
    }
};
static Callbacks callbacks;

static void stop() {
    portENTER_CRITICAL(&mux);
    const uint16_t id = peer;
    peer = BLE_HS_CONN_HANDLE_NONE;
    link.close();
    portEXIT_CRITICAL(&mux);
    if (!initialized) return;
    if (auto *ad = NimBLEDevice::getAdvertising()) ad->stop();
    if (server && id != BLE_HS_CONN_HANDLE_NONE) server->disconnect(id);
    if (NimBLEDevice::deinit(true)) {
        initialized = false;
        server = nullptr;
    }
}

static bool start() {
    if (initialized || !NimBLEDevice::init("Herz")) return false;
    initialized = true;
    // A new random static BLE address per window, separate from the ESP-NOW MAC.
    uint8_t addr[6];
    esp_fill_random(addr, sizeof addr);
    addr[5] |= 0xc0;
    if (!NimBLEDevice::setOwnAddr(addr) || !NimBLEDevice::setOwnAddrType(BLE_OWN_ADDR_RANDOM))
        return false;
#if !defined(MYNEWT_VAL_BLE_STORE_CONFIG_PERSIST) || MYNEWT_VAL_BLE_STORE_CONFIG_PERSIST
#error Use scripts/build_companion.py for RAM-only pairing
#endif
    NimBLEDevice::setSecurityAuth(true, false, true);
    NimBLEDevice::setSecurityInitKey(BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID);
    NimBLEDevice::setSecurityRespKey(BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID);
    NimBLEDevice::setSecurityIOCap(BLE_HS_IO_NO_INPUT_OUTPUT);
    server = NimBLEDevice::createServer();
    if (!server) return false;
    server->setCallbacks(&callbacks, false);
    server->advertiseOnDisconnect(false);
    auto *svc = server->createService(service);
    if (!svc) return false;
    auto *version = svc->createCharacteristic(info, NIMBLE_PROPERTY::READ, 5);
    const auto readable = NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::READ_ENC | NIMBLE_PROPERTY::NOTIFY;
    sessionChar = svc->createCharacteristic(session, readable, sizeof lastSession);
    stateChar = svc->createCharacteristic(state, readable, sizeof lastState);
    auto *cmd = svc->createCharacteristic(control, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_ENC, 20);
    if (!version || !sessionChar || !stateChar || !cmd) return false;
    const uint8_t caps[] = {1, FW_VERSION_MAJOR, FW_VERSION_MINOR, FW_VERSION_PATCH, 0x1f};
    version->setValue(caps, sizeof caps);
    cmd->setCallbacks(&callbacks);
    memset(lastSession, 0xff, sizeof lastSession);
    memset(lastState, 0xff, sizeof lastState);
    if (!server->start()) return false;
    auto *ad = NimBLEDevice::getAdvertising();
    if (!ad || !ad->addServiceUUID(service) || !ad->setName("Herz")) return false;
    portENTER_CRITICAL(&mux);
    link.open(millis());
    portEXIT_CRITICAL(&mux);
    return ad->start(60000);
}

static bool consumeButton(uint32_t held, bool otaBusy) {
    portENTER_CRITICAL(&mux);
    const Action action = button(link.phase, held);
    if (action == Confirm && millis() - verifyAt >= held) link.confirm(millis());
    portEXIT_CRITICAL(&mux);
    if (action == Cancel || (action == Open && !otaBusy && !start())) stop();
    return action != Normal;
}

static void frame(uint32_t now, uint8_t group, bool automatic, bool offline) {
    if (!initialized) return;
    portENTER_CRITICAL(&mux);
    now = millis();
    if (link.finding && now - link.findAt >= 3000) link.finding = false;
    const Link view = link;
    const uint16_t id = peer;
    portEXIT_CRITICAL(&mux);
    if (view.phase == Off || view.expired(now)) {
        stop();
        return;
    }
    displayPrefs = view.prefs;
    const uint8_t pairing[] = {uint8_t(view.phase), uint8_t(view.pattern), uint8_t(view.pattern >> 8)};
    const auto &p = view.prefs;
    const uint8_t report[] = {view.sequence, view.result, p.limit, p.cap(group), uint8_t(p.fixed),
                              uint8_t(automatic), uint8_t(p.custom), p.rgb[0], p.rgb[1], p.rgb[2], uint8_t(offline)};
    if (memcmp(pairing, lastSession, sizeof pairing)) {
        memcpy(lastSession, pairing, sizeof pairing);
        sessionChar->setValue(pairing, sizeof pairing);
        if (view.phase >= Verify) sessionChar->notify(id);
    }
    if (view.phase == Active && memcmp(report, lastState, sizeof report)) {
        memcpy(lastState, report, sizeof report);
        stateChar->setValue(report, sizeof report);
        stateChar->notify(id);
    }
    if (view.phase == Verify || view.finding) {
        for (int i = 0; i < 64; ++i) {
            const int bit = (i / 16) * 4 + (i % 8) / 2;
            leds[i] = (view.pattern & (1U << bit)) ? CRGB(0, 100, 255) : CRGB::Black;
        }
    } else if (view.phase == Advertising || view.phase == Connecting) {
        leds[0] = leds[7] = CRGB::Blue;
    }
}
}
