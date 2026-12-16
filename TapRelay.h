#pragma once
#include <stdint.h>
#include <string.h>

// Unter stateMux aufrufen. Ein globales Sendebudget begrenzt die Funklast.
class TapRelay {
    struct Entry {
        uint8_t mac[6];
        uint32_t count;
        uint8_t left;
    };
public:
    static constexpr unsigned capacity = 25;
private:
    Entry queue[capacity]{};
    unsigned head = 0, size = 0;
    uint32_t sentAt = 0, delayMs = 0;

public:
    bool enqueue(const uint8_t *mac, uint32_t count) {
        for (unsigned i = 0; i < size; ++i) {
            Entry &e = queue[(head + i) % capacity];
            if (memcmp(mac, e.mac, 6) == 0) {
                if (count > e.count) e.count = count;
                return true;
            }
        }
        if (size == capacity) return false;
        Entry &e = queue[(head + size) % capacity];
        memcpy(e.mac, mac, 6);
        e.count = count;
        e.left = 3;
        ++size;
        return true;
    }

    bool take(uint32_t now, uint8_t *mac, uint32_t &count) {
        if (now - sentAt < delayMs) return false;
        delayMs = 0;
        if (!size) return false;
        Entry &e = queue[head];
        memcpy(mac, e.mac, 6);
        count = e.count;
        sentAt = now;
        delayMs = 60;
        if (--e.left == 0) {
            head = (head + 1) % capacity;
            --size;
            delayMs = 1000;
        }
        return true;
    }
};
