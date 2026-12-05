#include "../firmware-esp32/include/input_protocol.h"
#include <cassert>
#include <cstring>
#include <string>
#include <iostream>

int main() {
    MousePacket packets[16];
    size_t count;
    auto parse = [&](const std::string& body) {
        return parseMouseBatch(body.data(), body.size(), packets, 16, count);
    };
    assert(parse("12,-4,0,0\n0,0,-2,0\n0,0,0,1\n"));
    assert(count == 3 && packets[0].dx == 12 && packets[0].dy == -4);
    assert(packets[1].scroll == -2 && packets[2].click == 1);
    assert(parse("-127,127,0,3\r\n0,0,0,0"));
    assert(count == 2 && packets[0].click == 3);
    for (const auto* invalid : {"", "\n", "1,2,3", "1,2,3,4\n", "1,2,3,-1\n",
                               "128,0,0,0\n", "-128,0,0,0\n", "1.5,0,0,0\n",
                               "999999999999999999,0,0,0\n", "0,0,0,1garbage",
                               "0,0,0,1\n\n", "0,0,0,1\ninvalid", "-,0,0,0"})
        assert(!parse(invalid));
    std::string batch;
    for (int i = 0; i < 16; ++i) batch += "1,0,0,0\n";
    assert(parse(batch) && count == 16);
    assert(!parse(batch + "1,0,0,0\n"));
    std::cout << "HTTP input parser: valid batches, boundaries, overflow and malformed input passed\n";
}
