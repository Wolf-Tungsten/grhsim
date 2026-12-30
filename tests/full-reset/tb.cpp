#include "grhsim_FullReset.hpp"

#include <cassert>

int main() {
    GrhSIM_FullReset dut;
    dut.init();
    dut.clock = 0;
    dut.arst1 = 0;
    dut.arst2 = 0;
    dut.srst = 0;
    dut.other_srst = 0;
    dut.en = 1;
    dut.d = 0xab;
    dut.eval();
    dut.clock = 1;
    dut.eval();
    dut.clock = 0;
    dut.eval();

    assert(dut.q_arb1 == 3);
    assert(dut.q_arb2 == 2);
    assert(dut.q_plain == 0xab);
    assert(dut.q_folded == 0xab);
    assert(dut.q_keep_async == 0xab);
    assert(dut.q_shared == 0xab);
    assert(dut.q_excluded_shared == 0xab);
    assert(dut.q_outside_shared == 0xab);
    assert(dut.q_excluded == 0xab);
    assert(dut.q_ignored == 0xab);
    assert(dut.q_ext == (0xab ^ 0x55));
    assert(dut.q_sync_child == 0xab);
    assert(dut.q_keep_sync == 0xab);

    // Async reset arst1 clears without a clock edge.
    dut.arst1 = 1;
    dut.eval();
    assert(dut.q_arb1 == 0);
    assert(dut.q_arb2 == 2);
    assert(dut.q_plain == 0);
    assert(dut.q_folded == 0);
    assert(dut.q_keep_async == 0xab);
    assert(dut.q_shared == 0);
    assert(dut.q_excluded_shared == 0xab);
    assert(dut.q_outside_shared == 0xab);
    assert(dut.q_excluded == 0xab);
    assert(dut.q_ignored == 0xab);
    dut.arst1 = 0;
    dut.eval();

    // Independent async reset arst2.
    dut.arst2 = 1;
    dut.eval();
    assert(dut.q_arb2 == 0);
    assert(dut.q_keep_async == 9);
    dut.arst2 = 0;
    dut.eval();

    // Synchronous full reset srst takes effect only on posedge clock.
    dut.srst = 1;
    dut.eval();
    assert(dut.q_sync_child == 0xab);
    assert(dut.q_keep_sync == 0xab);
    dut.clock = 1;
    dut.eval();
    dut.clock = 0;
    dut.eval();
    assert(dut.q_sync_child == 0);
    assert(dut.q_keep_sync == 0xab);
    assert(dut.q_folded == 5);

    // Existing sync reset inside SyncDomain remains active.
    dut.srst = 0;
    dut.other_srst = 1;
    dut.eval();
    dut.clock = 1;
    dut.eval();
    dut.clock = 0;
    dut.eval();
    assert(dut.q_keep_sync == 11);
    return 0;
}
