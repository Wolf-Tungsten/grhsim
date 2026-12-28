# XiangShan Kunminghu V3 CoreMark results

See the [performance tables](../README.md#4-performance) and the
[R22 measurements](../benchmarks/coremark-r22.csv). The older
[eight-process results](#december-23-eight-process-comparison) use a
different workload revision and timing method.

## December 28: source comparison

On December 28, 2026, we reran the v0.5.0 binaries (GRHSIM
`add3dc635a43`, Wolvrix `4aa64f46ff89`) against the development build
(Wolvrix `58d1281a046a`). Both used XiangShan `869d375d11` and DiffTest
`0a1c86716` (the same source tree as upstream `d68101d8e`).
The workload was one simulated core running `coremark-2-iteration.bin`
with NEMU DiffTest and DRAMsim3. All runs reached GOOD TRAP with 663,692
instructions, 297,307 guest cycles and the same CoreMark CRCs and DRAM results.

We used a Ryzen 9 7950X3D and Clang 22.1.8 with `-O3 -march=native`,
no PGO or BOLT, and no waveform, snapshot or coverage instrumentation.
Each simulation ran alone on physical cores 0, 0–7 or 0–15, respectively.
We verified 2 MiB executable page mappings in both builds. Only the
development build also requests huge pages for model data. The comparison
measures the whole build, not the effect of partitioning alone.

After one warm-up per binary, we timed v0.5.0, development, development,
v0.5.0 in that order for each thread count. Rates are 297,307 guest cycles
divided by the mean end-to-end wall time, including startup and shutdown.

| Host threads | v0.5.0 runs (s) | Development runs (s) | v0.5.0 (kHz) | Development (kHz) |
| --- | --- | --- | ---: | ---: |
| 1T | 55.63713, 55.44065 | 52.07984, 51.93517 | 5.353 | 5.717 |
| 8T | 11.46486, 11.45016 | 10.22078, 10.26845 | 25.949 | 29.021 |
| 16T | 11.21335, 11.28302 | 8.11234, 8.07583 | 26.432 | 36.731 |

The following 16T development builds started with prepared FIRRTL and
DiffTest interfaces. We timed generation and used build timestamps for
compilation and linking (`make -j18`). Other thread configurations built
concurrently. The totals exclude Chisel elaboration and GRHSIM installation.

| Trace support | Generation | Compile and link | Total | Peak generation RSS |
| --- | ---: | ---: | ---: | ---: |
| Off | 7:45 | 1:27 | 9:12 | 48.3 GiB |
| FST (default scope) | 11:06 | 11:55 | 23:01 | 51.1 GiB |

In separate FST-enabled tests, 1T, 8T and 16T matched all 445,633 CoreMark
commit records with LightSSS on and off. Ordinary traces, single- and
double-edge windows, and three fault replays matched across thread counts.
Checkpoint rollover also reproduced the parent failure cycle. Against the
older reference traces, all 4,641,336 shared fields matched by path, width,
timestamp and value. Nine internal `SimTop.state` names were absent; the
corresponding `SimTop.nets` paths remained observable in the ordinary trace.

## December 25: single-process comparison

On December 25, 2026, we measured the **v0.4.0 simulation engine** from source
(internal revision `0.3.1R22`, GRHSIM `cc97ee6`, Wolvrix `e157bc77`).
The results are not wheel measurements. Each run simulates one
Kunminghu V3 core (`DefaultConfig`) executing `coremark-2-iteration.bin`.
The thread count is the number of host threads for **one** simulation,
not the number of DUT cores, parallel jobs or independent processes.

### Inputs and tools

- XiangShan `002fcf7cce` with its own DiffTest `b9b1636a9` and
  ready-to-run `ace0e3f05` (CoreMark and the NEMU interpreter).
  We used DRAMsim3 `1d2a9bf` with `XiangShan.ini`.
- One elaboration produced split SystemVerilog and the shared
  `SimTop.fir` (SHA-256
  `d843fcb7aabd0167ad3fed6a70d94261f3337fa3aa35c559e926b5961580e4e8`).
  GRHSIM read the FIRRTL and Verilog helpers with
  `--firrtl-layer Verification.Assert`. Verilator 5.054 read the split
  SV with assertions and zero initialization. GSIM `4ffac76` read the
  same FIRRTL with `--supernode-max-size=15 --cpp-max-size-KB=8192`.
  Its DiffTest C++ interface came from a separate `GSIM=1` elaboration
  (`--difftest-config G`), not a different model input.
- Clang 22.1.8 compiled hot model code with
  `-O3 -march=native -fno-strict-aliasing`. GRHSIM disabled LLVM's x86
  conditional-move converter. Verilator disabled SLP vectorization for
  fast code and used `-O0` for slow code. All executables used 2 MiB
  linker alignment. No PGO, BOLT, waveform, coverage or snapshot builds.

### Timing a simulation

We ran one process at a time on a Ryzen 9 7950X3D, bound memory to NUMA
node 0 and disabled address randomization. 1T used CPU 0, 8T used CPUs
0–7 on the 96 MiB L3 CCD, and 16T used CPUs 0–15 across both CCDs
(96 and 32 MiB). No simulation used SMT siblings. Both multithreaded
backends used `--threads-dpi all`. GRHSIM pinned one thread per core
(one group of eight or two groups of eight); Verilator scheduled its
threads within the same CPU set. GSIM's `--threads` controls parsing,
not simulation.

Each pair ran in A–B–B–A order, with GRHSIM first and last. We ran
separate 1T pairs against GSIM and Verilator, reusing the same GRHSIM
binary but measuring its wall time again for each pair. We warmed
executable pages before each run and sampled thread placement, NUMA
policy and file-backed huge pages during the run. Wall time spans
process launch through exit, including startup, NEMU DiffTest, DRAMsim3
and shutdown. Commit traces were collected separately. For each binary,
divide its reported guest cycles by the mean of its two wall times in
seconds and by 1,000 to get kHz. Ratios use unrounded values. Each
[CSV row](../benchmarks/coremark-r22.csv) records both runs of one
binary in a pair. Match rows by `threads` and `baseline` to calculate
speedups. `text_pmd_kib` is the amount of executable text mapped with
huge pages, in KiB.

### Timing a build

The [Chisel-to-`emu` totals](../README.md#build-time-from-chisel-to-emu)
sum two separately timed stages: mean RTL generation time and one clean
simulator build. They are not single end-to-end runs. Build speedup is
baseline wall time divided by GRHSIM wall time for the same stages.
We exclude tool installation and building the DRAMsim3 library.

#### Chisel to RTL

We timed XiangShan's Make targets one at a time in FIRRTL, SV, SV,
FIRRTL order, with fresh output directories and a warm Scala compilation
cache. Both paths used one `DefaultConfig` core, a 60 GiB JVM heap and
DRAMsim3, with ChiselDB and Constantin disabled.

| Stage | Run 1 (s) | Run 2 (s) | Mean (s) |
| --- | ---: | ---: | ---: |
| Chisel → FIRRTL (`make sim-chirrtl`) | 83.63 | 86.66 | **85.15** |
| Chisel → split SV (`make sim-verilog`) | 359.97 | 361.78 | **360.88** |
| Of which: `firtool` | 273.36 | 275.88 | 274.62 |

The SV times include `firtool-1.162.0-param` and Make's postprocessing.
We timed the `firtool` subprocess separately for the breakdown only.
GRHSIM skips this conversion, giving a **4.24×** speedup for RTL generation.

#### Prepared RTL to linked `emu`

Each build started with RTL and DiffTest interfaces ready, an empty
simulator output directory and no compiler cache. We used XiangShan's
`emu` or `gsim` target with `-j22` and its bundled DiffTest backend.
The [CSV](../benchmarks/coremark-r22.csv) column `build_total_s` covers
only this stage. A separate single-thread reference trace ran during the
16T GRHSIM build and part of its 8T build. No builds overlapped the timed
simulations.

| Simulator | Simulation threads | Generate C++ (s) | Remaining build (s) | RTL → `emu` (s) |
| --- | ---: | ---: | ---: | ---: |
| GRHSIM | 1 | 318.71 | 35.61 | 354.32 |
| GSIM | 1 | 676.62 | 320.35 | 996.97 |
| Verilator | 1 | 224.75 | 203.38 | 428.13 |
| GRHSIM | 8 | 324.00 | 48.07 | 372.07 |
| Verilator | 8 | 273.05 | 191.11 | 464.16 |
| GRHSIM | 16 | 328.62 | 49.69 | 378.31 |
| Verilator | 16 | 273.05 | 193.19 | 466.24 |

Generation is the backend's reported wall time. The remainder includes
compilation, linking and Make overhead. At 16T, the Chisel-to-`emu` totals
are 85.15 + 378.31 = **463.46 s** for GRHSIM and 360.88 + 466.24 =
**827.12 s** for Verilator, a **1.78×** build speedup. With prepared RTL
alone the speedup is **1.23×** (466.24 / 378.31).

GSIM requires a separate `GSIM=1` elaboration for its DiffTest interface.
We compare only the prepared-input stage at 1T: 996.97 / 354.32 =
**2.81×**. We do not assign GRHSIM's elaboration time to GSIM.

### Correctness checks

All seven timed binaries passed NEMU DiffTest and reached `HIT GOOD TRAP`
at `0x80001ca0`. Separate traces matched the Verilator 1T reference on
all 445,633 commit records in order (SHA-256
`eef6b3d4373975cb7e79e09a515ae8728fbdcd3aad4f2f390383d6318f1d034c`).
The Verilator 1T reference used `-O1` for correctness checks only.
The timed 1T build used the same `-O3` fast-code flags as 8T and 16T.
All reported 663,692 instructions, 297,301 core cycles and 2,242 ms of
guest time, with the same five CRCs and identical DRAMsim3 output
(121 and 120 reads, no writes).

GRHSIM and Verilator agreed on 297,307 guest cycles and all 35,449
RTL counter records. GSIM reported 297,306 guest cycles. Grouping its
counters by timestamp, instance and name, 7 groups differed only in
order and 8 ROB latency values differed only in signed versus unsigned
64-bit printing. **18 link-credit values still differed**. Matching the
commit stream does not imply identical internal counters.

## December 23: eight-process comparison

The [December 23 raw data](../benchmarks/coremark.csv) include the
earlier trained and untrained builds. The 1T rows measure eight
simulations running concurrently; the 8T rows measure one simulation.
These results are not the baseline for the December 25 speedups.

| Simulator | 1T, eight processes (kHz each) | 1T, eight processes with PGO + BOLT (kHz each) | 8T, one process (kHz) |
| --- | ---: | ---: | ---: |
| GRHSIM | 4.472 | 5.796 | 22.045 |
| Verilator 5.054 | 0.614 | — | 4.119 |
| GSIM | 1.949 | 3.099 | — |

### Functional comparison

All seven binaries passed NEMU DiffTest and reached `HIT GOOD TRAP` at
`0x80001ca0`. Separate trace runs produced the same 445,746 commit records
in the same order, including timer reads of 88, 213 and 2,463. The commit
stream SHA-256 was
`5094d4f72ddbb1f28b89d3734fafe9601d15ddd68d189776fe5513f845c15618`.

| Binaries | Instructions | Core cycle count | Guest cycles used for timing | RTL counters differing from Verilator 1T |
| --- | ---: | ---: | ---: | ---: |
| Verilator 1T and 8T | 663,683 | 297,568 | 297,574 | 0 |
| GRHSIM 1T, 8T and optimized 1T | 663,683 | 297,568 | 297,574 | 0 |
| GSIM 1T and optimized 1T | 663,683 | 297,568 | 297,573 | 26 |

The RTL counter comparison aligns 35,443 reports by timestamp, instance
and counter name. GSIM differs on reorder-buffer latency and link-credit
counters. It also reports one fewer guest cycle. Each rate uses the guest
cycle count printed by that simulator. DRAMsim3 recorded 112 and 115 reads
on the two channels and no writes in all cases.

We checked each timed process for the same exit status, instruction and
cycle counts as its trace run, the same DRAM traffic, 2,250 ms of guest
time and five CoreMark CRCs (`e9f5`, `e714`, `1fd7`, `8e3a`, `72be`).

### Measurement method

We ran the tests on December 23, 2026. Each configuration uses
the same two-iteration CoreMark image on a single
XiangShan Kunminghu V3 core (DefaultConfig). The RTL follows mainline
`111107722f` with DiffTest `c161b6ee1` for simulator integration. GRHSIM
uses FIRRTL with SimJTAG Verilog, GSIM reads FIRRTL, and Verilator uses
split SystemVerilog from the same elaboration. The common `SimTop.fir`
SHA-256 is `cfe0d3ea4b02f73a8bc79742a872627fe79a48ed30da38dc3ebe5f45ad16c6d1`.

The host is an AMD Ryzen 9 7950X3D. We use CPUs 0–7 on the CCD with
96 MiB of L3 cache, with their SMT siblings offline and memory bound to
NUMA node 0. Builds, profile collection, code-page warm-up and commit
trace checks run outside the timed intervals. Each timed run includes
simulator startup, NEMU DiffTest, DRAMsim3 and shutdown.

- **1T** measures throughput under contention. Eight single-threaded
  processes share one executable, one process per physical core. Each
  batch starts at a barrier. Divide total guest cycles by the wall time
  from the first start to the last finish, then by eight and by 1,000 to
  obtain kHz per process. The table averages three batch rates.
- **8T** measures a single simulation using the whole CCD. Run one
  eight-thread process three times and average the three rates in kHz.
  We pin one thread to each core and check placement three times. Both
  simulators use `--threads 8 --threads-dpi all`.
- **Large pages** are 2 MiB file-backed executable pages. We warm each
  executable before timing, then sample `FilePmdMapped` in
  `/proc/<pid>/smaps` three times for every process. The
  [CSV](../benchmarks/coremark.csv) gives the mapped KiB, durations,
  guest cycles and executable hashes for each run. For 1T it also gives
  each worker's individual rate. These individual rates use each
  worker's own time and can differ from the rate based on batch time.
- **PGO and BOLT** use separate profiles for each simulator. We train
  an instrumented build on CoreMark, rebuild with the LLVM profile,
  collect branch samples on that build with `perf`, and apply LLVM BOLT.
  The optimized results describe the same workload used for training.

### Earlier build details

- GRHSIM `ee96d61` uses Wolvrix `633a7fcc` and
  `--firrtl-layer Verification.Assert`. Both thread counts start from the
  same simplification checkpoint, then partition and emit separately.
- GSIM `4ffac76` uses `--supernode-max-size=15 --cpp-max-size-KB=8192`.
  Verilator 5.054 uses the matching split RTL with assertions enabled
  and zero initialization.
- We use DRAMsim3 `1d2a9bf` with `XiangShan.ini`, and the CoreMark image
  `coremark-2-iteration.bin` and NEMU reference from ready-to-run `86874ae`.
- Clang 22.1.2 compiles the hot model code with
  `-O3 -march=native -fno-strict-aliasing`. GRHSIM disables Clang's x86
  conditional-move converter. Verilator uses `-fno-slp-vectorize` for
  fast code and `-O0` for slow code. The GRHSIM and GSIM instrumented
  training builds disable SLP vectorization. Their timed PGO builds
  enable it. All timing binaries use 2 MiB linker alignment.
- Each BOLT run uses `cycles:u` branch sampling at 7,979 Hz, ExtTSP
  block ordering, CDSort function ordering and cold splitting.

## Historical build time and peak memory

These earlier Kunminghu V2 measurements used different simulator revisions and build
settings from the performance matrix. Each cell reports one
measurement on the same host. Generation starts
from existing RTL. Clean `emu` builds used Clang 22.1.2 with `-j28` and
include DiffTest and linking. Peak memory covers the entire stage's
cgroup, including file cache. Training time is listed separately.

### SystemVerilog

GRHSIM took longer to build and used more peak memory than Verilator
on the same split SystemVerilog input.

| Stage | GRHSIM time | Verilator time | GRHSIM peak | Verilator peak |
| --- | ---: | ---: | ---: | ---: |
| Generate C++ | 199.68 s | 174.49 s | 14.20 GiB | 9.75 GiB |
| Build `emu` without PGO | 333.00 s | 108.74 s | 20.29 GiB | 12.66 GiB |
| Build instrumented `emu` | 336.66 s | 116.39 s | 20.08 GiB | 12.68 GiB |
| Build final PGO `emu` | 353.13 s | 121.89 s | 19.92 GiB | 12.57 GiB |

CoreMark training took 90.14 s for GRHSIM and 335.81 s for Verilator.
The clean GRHSIM rebuild reproduced the timed model's generated files
and PGO profile byte for byte. Verilator 5.051 devel (`daf582661`) used
DiffTest's default single-threaded mode with SLP vectorization disabled.

### GRHSIM (FIRRTL + SV) vs. GSIM (FIRRTL)

Compared with GSIM, GRHSIM used **36.5% less peak memory** to generate C++.
It reduced `emu` build time by **47.8%** without PGO and **76.5%** for
the final PGO build.

| Stage | GRHSIM time | GSIM time | GRHSIM peak | GSIM peak |
| --- | ---: | ---: | ---: | ---: |
| Generate C++ | 420.94 s | 436.66 s | 57.38 GiB | 90.36 GiB |
| Build `emu` without PGO | 77.38 s | 148.16 s | 2.35 GiB | 7.24 GiB |
| Build instrumented `emu` | 83.01 s | 169.69 s | 2.53 GiB | 7.84 GiB |
| Build final PGO `emu` | 75.27 s | 320.29 s | 2.34 GiB | 7.97 GiB |

CoreMark training for these earlier clean builds took 75.91 s for GRHSIM
and 128.09 s for GSIM.
