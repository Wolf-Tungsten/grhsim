from pathlib import Path
import subprocess


diagnostics = Path("generate.log").read_text()
skipped = {
    "same_clock": "sampling the clock",
    "xcheck": "X/Z values",
    "xparam": "X/Z parameter",
    "unknown": "unsupported property call $isunknown",
    "future": "unsupported temporal",
    "history": "unsupported property call $past",
    "disabled": "disable iff",
    "dynamic": "only constant diagnostic actions",
}
for label, reason in skipped.items():
    assert f"Skipping unsupported concurrent assertion {label}: {reason}" in diagnostics, diagnostics
assert f"Skipped concurrent assertions: {len(skipped)}\n" in diagnostics, diagnostics

normal = subprocess.run(["./sim"], capture_output=True, text=True, check=True)
log = normal.stdout + normal.stderr
assert log.count("Assertion failed old_q at tests/assertions/Check.sv:") == 1, log
assert log.count("not ready") == 1, log
assert log.count("conditional failed") == 1, log
assert log.count("named failed") == 1, log
assert log.count("accepted") == 1, log
assert log.count("combination failed") == 1, log
assert log.count("[error]") == 1 and "skipped" not in log, log

fatal = subprocess.run(["./sim", "fail"], capture_output=True, text=True)
assert fatal.returncode == 1, fatal
assert "[fatal] Assertion check_valid at tests/assertions/Check.sv:3:" in fatal.stderr, fatal
assert "valid must be high" in fatal.stderr, fatal
