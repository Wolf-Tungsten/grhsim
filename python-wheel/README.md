# GRHSIM Python wheel

From the release checkout, run the full local release check with Docker,
Git and GNU Make.

```sh
make -C python-wheel release
```

The default base image is `grhsim-test:ubuntu22.04-clang22.1.8`. Set
`WHEEL_BASE` to use a compatible local image. It needs CPython 3.10,
pip, GNU Make, Clang 22.1.8, libstdc++ 11 headers and `zlib1g-dev` on x86-64.
The wheel ships libfst and uses system zlib (`-lz`).
To build the base image from the playground root, run
`make -C docker/grhsim build check`. Docker installs Clang 22.1.8 from
the LLVM repository for Ubuntu 22.04.

The first build downloads dependencies. Adjust
`CMAKE_BUILD_PARALLEL_LEVEL` to change the default four build jobs.

The output under `build/wheel/dist/` targets CPython 3.10 on x86-64 Linux
with glibc 2.35 or newer. The release command builds and verifies local
artifacts without uploading them.

## Individual steps

Run these targets from `python-wheel/`.

- `make wheel` initializes submodules, builds with Clang 22 and statically
  links libstdc++ 11 in the builder container. It runs `auditwheel repair`
  for `manylinux_2_35_x86_64` and checks the resulting wheel before copying
  it into the release directory. The CLI uses the event partitioner and
  omits the optional Mt-KaHyPar backend.
- `make wheel-audit` checks existing release wheels offline. It validates
  filename and metadata tags, the glibc and CPU baseline, Wolvrix libraries,
  dynamic dependencies and runtime search paths. It rejects bundled zlib
  headers and libraries. The JSON reports in
  `build/wheel/audit/` include the wheel SHA-256 and the auditwheel results.
- `make test-wheel` installs each wheel in a fresh offline base container
  and checks the installed skill, accumulator totals, FST waveform and coverage reports.
- `make test-wheel-audit` runs the release policy tests.

For standalone audits and installation tests, set `WHEEL_DIR` to select
a different input directory.
