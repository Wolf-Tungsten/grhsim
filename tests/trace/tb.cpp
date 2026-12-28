#include "grhsim_Trace.hpp"
#include "fstapi.h"

#include <bitset>
#include <cassert>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

int main() {
    GrhSIM_Trace dut;
    dut.init();
    GrhSIM_Trace::Debug debug(dut);
    debug.configure_waveform(true, "trace.fst");
    for (unsigned time = 0; time < 4; ++time) {
        dut.data = time * 257;
        dut.clock = time % 2;
        debug.eval();
        debug.dump_waveform(time);
    }
    debug.configure_waveform(false);

    auto* reader = fstReaderOpen("trace.fst");
    assert(reader && fstReaderGetAliasCount(reader) >= 4096);
    std::bitset<4096> taps;
    std::bitset<2> saved;
    std::vector<std::string> scopes;
    char bits[17];
    while (auto* entry = fstReaderIterateHier(reader)) {
        if (entry->htyp == FST_HT_SCOPE) {
            scopes.emplace_back(entry->u.scope.name);
            if (scopes.back() == "lane") assert(entry->u.scope.typ == FST_ST_VCD_GENERATE);
            if (scopes.back() == "tap") assert(std::strcmp(entry->u.scope.component, "Tap") == 0);
        }
        if (entry->htyp == FST_HT_UPSCOPE) scopes.pop_back();
        if (entry->htyp == FST_HT_VAR && !std::strcmp(entry->u.var.name, "saved") && scopes.at(1) == "state") {
            assert(scopes.size() == 4 && scopes[2] == "capture");
            const auto index = std::stoul(scopes[3]);
            assert(index < saved.size() && !saved.test(index));
            const auto* value = fstReaderGetValueFromHandleAtTime(reader, 3, entry->u.var.handle, bits);
            assert(value && std::stoul(value, nullptr, 2) == 3 * 257 + index);
            saved.set(index);
        }
        if (entry->htyp != FST_HT_VAR || std::strcmp(entry->u.var.name, "result")) continue;
        assert(entry->u.var.direction == FST_VD_OUTPUT);
        if (scopes.size() == 1) continue;
        assert(scopes.size() == 5 && scopes[1] == "nets" && scopes[2] == "lane" && scopes[4] == "tap");
        assert(entry->u.var.length == 16);
        const auto handle = entry->u.var.handle;
        const auto sample = [&](unsigned time) {
            const auto* value = fstReaderGetValueFromHandleAtTime(reader, time, handle, bits);
            assert(value);
            return std::stoul(value, nullptr, 2);
        };
        const auto seed = sample(0) ^ 0x55aa;
        const auto index = seed ^ (seed >> 3) ^ (seed >> 6) ^ (seed >> 9) ^ (seed >> 12) ^ (seed >> 15);
        assert(index < taps.size());
        assert(scopes[3] == std::to_string(index));
        assert(!taps.test(index));
        taps.set(index);
        for (unsigned time = 1; time < 4; ++time) {
            const auto sum = index + time * 257;
            assert(sample(time) == (sum ^ (sum >> 3) ^ 0x55aa));
        }
    }
    assert(scopes.empty() && taps.all() && saved.all());
    fstReaderClose(reader);
}
