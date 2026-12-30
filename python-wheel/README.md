# GRHSIM Python wheel

From the release checkout, run the full local release check with Docker,
Git and GNU Make.

```sh
make -C python-wheel release
```

For a release candidate, also run the bundled UVM adder against your own
UVM Core tree: `make -C python-wheel release UVM_CORE=/path/to/uvm-core`.
The offline test mounts the tree read-only. Neither the build nor the wheel
downloads or bundles UVM Core. SVVM, the DPI header and the model adapter
files are always included.

The default base image is `grhsim-test:ubuntu22.04-clang22.1.8`. Set
`WHEEL_BASE` to use a compatible local image. It needs CPython 3.10,
pip, GNU Make, Clang 22.1.8, libstdc++ 11 headers and `zlib1g-dev` on x86-64.
The wheel ships libfst and uses system zlib (`-lz`).
If the default image is unavailable, pass `WHEEL_BASE=your-image:tag` to
the Make target using a local Ubuntu 22.04 image with these dependencies.

The first build downloads dependencies. Adjust
`CMAKE_BUILD_PARALLEL_LEVEL` to change the default four build jobs.

The output under `build/wheel/dist/` targets CPython 3.10 on x86-64 Linux
with glibc 2.35 or newer. The release command builds and verifies local
artifacts without uploading them.

To stage all three files locally, use `make -C python-wheel package`
with Python 3.11+ and optionally `UVM_CORE=/path/to/uvm-core`. It runs the
release checks and writes the wheel, `wheel-audit.json` and `SHA256SUMS`
under `build/wheel/publish/vX.Y.Z/`. It does not call GitHub CLI, create a
tag or upload a draft.

## Individual steps

Run these targets from `python-wheel/`.

- `make wheel` initializes submodules, builds with Clang 22 and statically
  links libstdc++ 11 in the builder container. It runs `auditwheel repair`
  for `manylinux_2_35_x86_64` and checks the resulting wheel before copying
  it into the release directory. The CLI uses the event partitioner.
- `make wheel-audit` checks existing release wheels offline. It validates
  filename and metadata tags, the glibc and CPU baseline, SVVM, Wolvrix libraries,
  dynamic dependencies and runtime search paths. It rejects bundled zlib
  headers and libraries. The JSON reports in
  `build/wheel/audit/` include the wheel SHA-256 and the auditwheel results.
- `make test-wheel` installs each wheel in a fresh offline base container
  and checks the installed skill, four-state model generation, inline SV,
  runtime plusargs, the DPI header, accumulator totals, FST waveform and
  coverage reports. Without `UVM_CORE`
  it checks the missing-library diagnostic instead of running the UVM adder.
  The combined `release` target tests only the configured version.
- `make test-wheel-audit` runs the release policy tests.

For standalone audits and installation tests, set `WHEEL_DIR` to select
a different input directory.

## Publish a GitHub release

Run from `python-wheel/` on the maintainer's machine. Publishing requires
Python 3.11+ for TOML support and GitHub CLI authenticated to github.com
with write access to `Wolf-Tungsten/grhsim`. Use `gh auth login` or supply
`GH_TOKEN` through the environment. A fine-grained token needs Contents
read and write access. Keep credentials out of the checkout.

Set `project.version` in `pyproject.toml` to a new stable X.Y.Z version.
Commit and push the Wolvrix revision first, then push the release commit to
`main`. Start from a clean checkout with the local Docker base image available.

```sh
make publish-check
make publish
```

- `make publish-check` only reads Git and GitHub state. It checks the
  branch, clean tree, remote commit, permissions, version availability and
  Wolvrix pin. It does not build, push commits or create a release.
- `make publish` runs those checks and `make release`, verifies the exact
  versioned wheel against the audit report and prepares three files under
  `build/wheel/publish/vX.Y.Z/`. It uploads the wheel, `wheel-audit.json`
  and `SHA256SUMS` to a draft. After verifying GitHub's SHA-256 digests,
  it publishes the release and checks the tag against the original commit.
- `make publish-draft` performs the same build and upload but stops at the
  verified draft. Use this **instead of** `make publish` for manual review.
  Publish the reviewed draft in GitHub.
- `make test-publish` runs offline tests of the publication safeguards.

Existing tags, releases and drafts block publication. If a network or
verification step fails, inspect the release on GitHub before retrying.
A partial draft may remain. Check its target and attachments, then finish
it manually or discard the unpublished draft before rerunning. Use a new
version for corrections to a published release.
