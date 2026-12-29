# Four-state model tests

From the GRHSIM source root, build SVVM and the matching Python bindings,
then run the tests with the bundled DPI header:

```sh
make py_install
make -C tests/map/four-state -j4 check
```

The suite compares packed and separate-plane models over 520 observations.
It checks initialization seeds, nonblocking assignments, and four-state DPI
calls from both the testbench and the DUT. Logs and traces are written to
`build/map-four-state` by default. Use a fresh `MAP_DIR` for alternate flags.

To exercise the [time-zero callback](../../../docs/four-state.md#connecting-the-time-zero-callback):

```sh
make -C tests/map/four-state driven-candidate DRIVEN_HOOK=1 MAP_DIR="$PWD/build/map-hook"
```

The optional `check-firtool` target requires `FIRTOOL=/path/to/firtool`.
