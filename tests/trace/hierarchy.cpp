#include "grhsim_Hierarchy.hpp"
#include "fstapi.h"

#include <cassert>
#include <cstring>
#include <map>
#include <string>
#include <vector>

int main() {
    GrhSIM_Hierarchy dut;
    dut.init();
#ifdef STATE_ONLY
    auto& observer = dut;
#else
    GrhSIM_Hierarchy::Debug observer(dut);
#endif
    observer.configure_waveform(true, "hierarchy.fst");
    dut.bus__DOT__payload__DOT__data = 37;
    for (unsigned time = 0; time < 4; ++time) {
        dut.clock = time % 2;
        observer.eval();
        observer.dump_waveform(time);
    }
    assert(dut.result__DOT__data == 37);
    observer.configure_waveform(false);
    auto* reader = fstReaderOpen("hierarchy.fst");
    assert(reader);
    std::map<std::string, std::string> modules;
    struct Signal {
        fstHandle handle;
        unsigned length;
        unsigned direction;
    };
    std::map<std::string, Signal> signals;
    std::vector<std::string> scopes{""};
    while (auto* entry = fstReaderIterateHier(reader)) {
        if (entry->htyp == FST_HT_SCOPE) {
            const auto path = scopes.back() + entry->u.scope.name;
            assert(modules.emplace(path, entry->u.scope.component).second);
            scopes.push_back(path + ".");
        } else if (entry->htyp == FST_HT_UPSCOPE) {
            assert(scopes.size() > 1);
            scopes.pop_back();
        } else if (entry->htyp == FST_HT_VAR) {
            const auto& var = entry->u.var;
            const std::string path = scopes.back() + var.name;
            assert(path.find("__DOT__") == path.npos && path.find('$') == path.npos);
            assert(signals.emplace(path, Signal{var.handle, var.length, var.direction}).second);
            if (path.ends_with("bus.payload.data")) assert(!std::strcmp(var.name, "bus.payload.data"));
        }
    }
    assert(scopes.size() == 1);
    assert(signals.at("Hierarchy.bus.payload.data").direction == FST_VD_INPUT);
    assert(signals.at("Hierarchy.result.data").direction == FST_VD_OUTPUT);
    const auto checkStage = [&](const std::string& path) {
        assert(modules.at(path) == "Pipeline");
        assert(modules.at(path + ".stage") == "Stage");
        char bits[9];
        const auto& saved = signals.at(path + ".stage.saved.data");
        assert(saved.length == 8);
        const auto* value = fstReaderGetValueFromHandleAtTime(reader, 3, saved.handle, bits);
        assert(value && !std::strcmp(value, "00100101"));
    };
    checkStage("Hierarchy.state.pipeline");
#ifdef STATE_ONLY
    assert(!modules.contains("Hierarchy.nets"));
#else
    checkStage("Hierarchy.nets.pipeline");
    assert(signals.at("Hierarchy.nets.pipeline.stage.bus.payload.data").direction == FST_VD_INPUT);
    assert(signals.at("Hierarchy.nets.pipeline.stage.result.data").direction == FST_VD_OUTPUT);
#endif
    fstReaderClose(reader);
}
