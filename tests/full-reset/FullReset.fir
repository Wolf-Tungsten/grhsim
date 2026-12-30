FIRRTL version 6.0.0
circuit FullReset :%[[
  {"class":"sifive.enterprise.firrtl.FullAsyncResetAnnotation","target":"~|ResetRRArbiter>reset"},
  {"class":"circt.FullResetAnnotation","target":"~|AsyncDomain>late_rst","resetType":"async"},
  {"class":"circt.FullResetAnnotation","target":"~|SyncDomain>srst","resetType":"sync"},
  {"class":"circt.ExcludeFromFullResetAnnotation","target":"~|ExcludedLeaf"},
  {"class":"sifive.enterprise.firrtl.IgnoreFullAsyncResetAnnotation","target":"~|IgnoredLeaf"},
  {"class":"circt.ExcludeFromFullResetAnnotation","target":"~|AsyncDomain/excluded_shared:SharedLeaf"}
]]
  extmodule ExtPass :
    input a : UInt<8>
    output y : UInt<8>
    defname = ExtPass

  module ResetRRArbiter :
    input clock : Clock
    input reset : Reset
    input en : UInt<1>
    input d : UInt<2>
    output q : UInt<2>
    reg lastGrant : UInt<2>, clock
    when en :
      connect lastGrant, d
    connect q, lastGrant

  module SharedLeaf :
    input clock : Clock
    input d : UInt<8>
    output q : UInt<8>
    reg r : UInt<8>, clock
    connect r, d
    connect q, r

  module ExcludedLeaf :
    input clock : Clock
    input d : UInt<8>
    output q : UInt<8>
    reg r : UInt<8>, clock
    connect r, d
    connect q, r

  module IgnoredLeaf :
    input clock : Clock
    input d : UInt<8>
    output q : UInt<8>
    reg r : UInt<8>, clock
    connect r, d
    connect q, r

  module AsyncDomain :
    input clock : Clock
    input arst : AsyncReset
    input arst2 : AsyncReset
    input srst : UInt<1>
    input d : UInt<8>
    output q_plain : UInt<8>
    output q_folded : UInt<8>
    output q_keep_async : UInt<8>
    output q_shared : UInt<8>
    output q_excluded_shared : UInt<8>
    output q_excluded : UInt<8>
    output q_ignored : UInt<8>
    output q_ext : UInt<8>
    reg plain : UInt, clock
    connect plain, d
    connect q_plain, plain
    regreset folded : UInt<8>, clock, srst, UInt<8>(5)
    connect folded, d
    connect q_folded, folded
    regreset keep_async : UInt<8>, clock, arst2, UInt<8>(9)
    connect keep_async, d
    connect q_keep_async, keep_async
    inst shared of SharedLeaf
    connect shared.clock, clock
    connect shared.d, d
    connect q_shared, shared.q
    inst excluded_shared of SharedLeaf
    connect excluded_shared.clock, clock
    connect excluded_shared.d, d
    connect q_excluded_shared, excluded_shared.q
    inst excluded of ExcludedLeaf
    connect excluded.clock, clock
    connect excluded.d, d
    connect q_excluded, excluded.q
    inst ignored of IgnoredLeaf
    connect ignored.clock, clock
    connect ignored.d, d
    connect q_ignored, ignored.q
    inst ext of ExtPass
    connect ext.a, d
    connect q_ext, ext.y
    node late_rst = arst

  module SyncChild :
    input clock : Clock
    input d : UInt<8>
    output q : UInt<8>
    reg r : UInt<8>, clock
    connect r, d
    connect q, r

  module SyncDomain :
    input clock : Clock
    input srst : Reset
    input other_srst : UInt<1>
    input d : UInt<8>
    output q_child : UInt<8>
    output q_keep_sync : UInt<8>
    inst child of SyncChild
    connect child.clock, clock
    connect child.d, d
    connect q_child, child.q
    regreset keep_sync : UInt<8>, clock, other_srst, UInt<8>(11)
    connect keep_sync, d
    connect q_keep_sync, keep_sync

  public module FullReset :
    input clock : Clock
    input arst1 : AsyncReset
    input arst2 : AsyncReset
    input srst : UInt<1>
    input other_srst : UInt<1>
    input en : UInt<1>
    input d : UInt<8>
    output q_arb1 : UInt<2>
    output q_arb2 : UInt<2>
    output q_plain : UInt<8>
    output q_folded : UInt<8>
    output q_keep_async : UInt<8>
    output q_shared : UInt<8>
    output q_excluded_shared : UInt<8>
    output q_outside_shared : UInt<8>
    output q_excluded : UInt<8>
    output q_ignored : UInt<8>
    output q_ext : UInt<8>
    output q_sync_child : UInt<8>
    output q_keep_sync : UInt<8>
    inst arb1 of ResetRRArbiter
    connect arb1.clock, clock
    connect arb1.reset, arst1
    connect arb1.en, en
    connect arb1.d, bits(d, 1, 0)
    connect q_arb1, arb1.q
    inst arb2 of ResetRRArbiter
    connect arb2.clock, clock
    connect arb2.reset, arst2
    connect arb2.en, en
    connect arb2.d, bits(d, 3, 2)
    connect q_arb2, arb2.q
    inst async_dom of AsyncDomain
    connect async_dom.clock, clock
    connect async_dom.arst, arst1
    connect async_dom.arst2, arst2
    connect async_dom.srst, srst
    connect async_dom.d, d
    connect q_plain, async_dom.q_plain
    connect q_folded, async_dom.q_folded
    connect q_keep_async, async_dom.q_keep_async
    connect q_shared, async_dom.q_shared
    connect q_excluded_shared, async_dom.q_excluded_shared
    connect q_excluded, async_dom.q_excluded
    connect q_ignored, async_dom.q_ignored
    connect q_ext, async_dom.q_ext
    inst outside_shared of SharedLeaf
    connect outside_shared.clock, clock
    connect outside_shared.d, d
    connect q_outside_shared, outside_shared.q
    inst sync_dom of SyncDomain
    connect sync_dom.clock, clock
    connect sync_dom.srst, srst
    connect sync_dom.other_srst, other_srst
    connect sync_dom.d, d
    connect q_sync_child, sync_dom.q_child
    connect q_keep_sync, sync_dom.q_keep_sync
