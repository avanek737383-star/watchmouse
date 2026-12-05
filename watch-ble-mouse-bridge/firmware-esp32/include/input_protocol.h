#pragma once
#include <cstddef>
#include <cstdint>

struct MousePacket {
    int dx, dy, scroll, click;
};

// Parse the whole batch before applying any input. No allocation or partial clicks.
inline bool parseMouseBatch(const char* data, size_t length, MousePacket* packets,
                            size_t capacity, size_t& count) {
    count = 0;
    size_t pos = 0;
    while (pos < length) {
        if (count == capacity) return false;
        int values[4];
        for (size_t field = 0; field < 4; ++field) {
            bool negative = pos < length && data[pos] == '-';
            if (negative) ++pos;
            if (pos == length || data[pos] < '0' || data[pos] > '9') return false;
            int value = 0;
            while (pos < length && data[pos] >= '0' && data[pos] <= '9') {
                value = value * 10 + data[pos++] - '0';
                if (value > 127) return false;
            }
            values[field] = negative ? -value : value;
            if (field < 3 && (pos == length || data[pos++] != ',')) return false;
        }
        if (values[3] < 0 || values[3] > 3) return false;
        if (pos < length && data[pos] == '\r') ++pos;
        if (pos < length && data[pos++] != '\n') return false;
        packets[count++] = {values[0], values[1], values[2], values[3]};
    }
    return count != 0;
}
