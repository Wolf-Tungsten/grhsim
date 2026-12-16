# GRHSIM

GRHSIM reads FIRRTL, SystemVerilog and Verilog together and emits a C++20
simulation model. Wolvrix resolves the hierarchy across languages, including
FIRRTL external modules implemented in SV.

Release models omit GRHSIM's internal execution counters. The generated
`perf_counters()` accessor returns zeroes. Performance counters in the input
design, including XiangShan's `XSPerf`, continue to operate normally.

## Install

Run these commands from the release checkout. The build uses Git, GNU Make,
Clang, Python 3 with venv and development headers, and the zlib and hwloc
development libraries.

```sh
./install.sh
export PATH="$PWD/bin:$PATH"
grhsim --help
```

The command locates `build/venv` relative to its own file. You can run it from
any directory without activating the environment. Run `make test` after
installation to compile and exercise a mixed-language model.

## Generate a model

```sh
grhsim --cc --top-module SimTop --Mdir build/model \
    SimTop.fir SimJTAG.v -Ibuild/generated-src +define+DIFFTEST
```

Pass `.fir`, `.firrtl`, `.sv` and `.v` files in one list. For example, the
same inputs can be placed in `sources.f` and read with
`grhsim --top-module SimTop --Mdir build/model -f sources.f`.

```text
SimTop.fir
SimJTAG.v
-Ibuild/generated-src
+define+DIFFTEST
```

- `-f` resolves entries against the working directory. `-F` resolves them
  against the containing list. Lists can nest and use shell-style quoting.
- `-I DIR` or `+incdir+DIR` searches for SV includes, missing modules and
  FIRRTL black-box resources. `-D NAME[=VALUE]` and `+define+NAME[=VALUE]`
  set SV macros. Use `-y DIR` or `-v FILE` for SV libraries.
- `--cc` is the default. Use a dedicated output directory per top.
  `--Mdir` defaults to `obj_dir`.

## DiffTest

With the GRHSIM backend in XiangShan and DiffTest, run these commands from
the XiangShan root with `grhsim` and `clang++` on `PATH`.

```sh
make emu GRHSIM=1 -j8
make test-grhsim -j8
```

`make emu-mk GRHSIM=1` stops after generating the C++ model in
`build/grhsim-compile/model`. DiffTest passes the FIRRTL and Verilog sources
together, builds `libgrhsim_SimTop.a` with the emitted Makefile and links
the DPI-C implementations into the emulator. To reuse a separately generated
model, set `GRHSIM_MODEL_DIR` to its absolute directory and use the matching
DiffTest generated sources.
