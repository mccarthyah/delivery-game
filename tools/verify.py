"""Run Godot checks with timeouts and fail on engine errors, even with exit code 0."""
from pathlib import Path
import argparse
import os
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--godot", default="godot")
parser.add_argument("--skip-import", action="store_true")
args = parser.parse_args()
output = ROOT / "build" / "qa"
output.mkdir(parents=True, exist_ok=True)
(ROOT / "build" / ".gdignore").touch()
env = os.environ.copy()
# Test processes never read/write the real player's user data, including startup.
if sys.platform == "win32":
    env["APPDATA"] = str(output / "userdata")
else:
    env["XDG_DATA_HOME"] = str(output / "userdata")


def run(name, arguments):
    command = [args.godot, "--headless", "--path", str(ROOT),
               "--rendering-method", "gl_compatibility",
               "--log-file", str(output / (name + "_engine.log")), *arguments]
    try:
        result = subprocess.run(command, cwd=ROOT, env=env, capture_output=True,
                                text=True, encoding="utf-8", errors="replace", timeout=180)
    except subprocess.TimeoutExpired:
        raise SystemExit(f"FAIL {name}: timed out")
    text = result.stdout + result.stderr
    (output / (name + ".log")).write_text(text, encoding="utf-8")
    errors = re.findall(r"^\s*(?:SCRIPT ERROR:|ERROR:|.*\bFAIL\b).*", text, re.M)
    if result.returncode or errors:
        print(text[-14000:])
        raise SystemExit(f"FAIL {name}: exit={result.returncode}, errors={len(errors)}")
    for line in text.splitlines():
        if "checks," in line or line.startswith("SEED_SWEEP"):
            print(line)
    return text


if not args.skip_import:
    run("import", ["--import"])
run("functional", ["--script", "res://tests/run_tests.gd"])
run("development", ["--script", "res://tests/test_development.gd"])
first = run("seeds_first", ["--script", "res://tests/seed_sweep.gd"])
second = run("seeds_second", ["--script", "res://tests/seed_sweep.gd"])
digests = [re.search(r"digest=([0-9a-f]+)", text) for text in (first, second)]
if not all(digests) or digests[0][1] != digests[1][1]:
    raise SystemExit("FAIL seed determinism differs between processes")
print("PASS all checks, including matching seed digests across processes")
