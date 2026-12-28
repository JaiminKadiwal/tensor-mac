"""Builds the MAC's UVM bench with Vivado's xsim, runs both tests and judges the logs (used by `make uvm`).

xsim can exit 0 after a UVM_ERROR, so a run passes only if its log proves it: the test reached its report,
both UVM severity counts are 0 and the scoreboard compared something.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BENCH = ["dv/uvm/mac_if.sv", "dv/uvm/mac_uvm_pkg.sv", "dv/uvm/mac_uvm_top.sv"]
SNAPSHOT = "mac_uvm"
# Bins a random seed may miss: the extreme sums are the corner test's job, and reset with clear is rare.
RANDOM_MAY_MISS = ("extremes.", "control.rst1_clear1")

parser = argparse.ArgumentParser()
parser.add_argument("--seeds", type=int, nargs="+", default=[1, 2, 3, 4, 5], help="random test seeds")
parser.add_argument("--mac", default="rtl/core/mac.sv", help="MAC to test (a broken copy, to test the bench)")
parser.add_argument("--out", default="sim/uvm", help="output folder, emptied first")
parser.add_argument("--jobs", type=int, default=3, help="simulations at once")
args = parser.parse_args()

out = (ROOT / args.out).resolve()
vivado = os.environ.get("VIVADO_BIN", "C:/AMDDesignTools/2026.1/Vivado/bin")
windows_tools = vivado[1:2] == ":"      # a drive letter: Windows Vivado, started from WSL or Windows


def rel(path):
    """Path as seen from the output folder: the same text works for WSL and for Windows tools."""
    return os.path.relpath(ROOT / path, out).replace("\\", "/")


def tool(name, options, log, folder=out):
    """Run one Vivado tool in a folder. Options go through a file so cmd.exe can't split them at '='."""
    option_file = folder / f"{log}.f"
    option_file.write_text(options + "\n")
    exe = ["cmd.exe", "/c", f"{vivado}/{name}.bat".replace("/", "\\")] if windows_tools else [f"{vivado}/{name}"]
    with open(folder / f"{log}.log", "w") as f:
        try:
            code = subprocess.run(exe + ["-f", option_file.name], cwd=folder, stdout=f, stderr=subprocess.STDOUT,
                                  timeout=600).returncode
        except subprocess.TimeoutExpired:
            code = "timeout"
    text = (folder / f"{log}.log").read_text(errors="replace")
    return code, text


def build():
    sources = " ".join([rel("rtl/pkg/tmac_pkg.sv"), rel(args.mac)] + [rel(f) for f in BENCH])
    steps = [("xvlog", f"-sv -L uvm -i {rel('dv/uvm')} {sources}"),
             ("xelab", f"-L uvm -timescale 1ns/1ps -s {SNAPSHOT} mac_uvm_top")]
    for name, options in steps:
        code, text = tool(name, options, name)
        errors = [line for line in text.splitlines() if line.startswith(("ERROR", "FATAL"))]
        if code != 0 or errors:
            print("\n".join(errors[:5]))
            sys.exit(f"UVM FAIL: {name} failed (exit {code}), see {out / name}.log")


def simulate(job):
    # xsim keeps run settings inside the snapshot folder: runs that share one swap tests and seeds.
    test, seed = job
    folder = out / f"{test}_{seed}"
    shutil.copytree(out / "xsim.dir", folder / "xsim.dir")
    code, text = tool("xsim", f"{SNAPSHOT} -testplusarg UVM_TESTNAME={test} -sv_seed {seed} -R", "xsim", folder)
    return test, seed, folder / "xsim.log", judge(test, code, text)


def judge(test, code, text):
    """Read one log. A pass is an empty list of problems."""
    problems = []
    if code != 0:
        problems.append(f"xsim exit {code}")
    if re.search(r"^(ERROR|FATAL|Fatal|Error)\b", text, re.M):
        problems.append("simulator error")
    for severity in ("UVM_ERROR", "UVM_FATAL"):
        total = re.search(rf"^{severity} :\s+(\d+)", text, re.M)
        messages = len(re.findall(rf"^{severity} (?!:)", text, re.M))
        if total is None:
            problems.append(f"no {severity} count in the report")
        if messages or (total and int(total[1])):
            problems.append(f"{severity} x{max(messages, int(total[1]) if total else 0)}")
    result = re.search(r"\[RESULT\] test=(\w+) stimulus=(\w+) checks=(\d+) mismatches=\d+ coverage=([\d.]+)", text)
    ran, stimulus, checks, coverage = (result[1], result[2], int(result[3]), float(result[4])) if result \
        else ("nothing", "", 0, 0.0)
    if result is None:
        problems.append("stopped before its report")
    elif ran != test:
        problems.append(f"ran {ran}")
    elif checks == 0:
        problems.append("0 checks")
    bins = {name: int(n) for name, n in re.findall(r"^BIN (\S+) (\d+)", text, re.M)}
    return problems, stimulus, checks, coverage, bins


def main():
    if out == ROOT or out in ROOT.parents or (out.exists() and any(out.iterdir()) and not (out / "xvlog.f").exists()):
        sys.exit("--out must be a new folder or one this script made: it is emptied first")
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    build()

    jobs = [("mac_corner_test", 1)] + [("mac_random_test", seed) for seed in args.seeds]
    with ThreadPoolExecutor(args.jobs) as pool:
        runs = list(pool.map(simulate, jobs))

    failed, total, hits, seen = 0, 0, {}, {}
    for test, seed, log, (problems, stimulus, checks, coverage, bins) in runs:
        if stimulus and stimulus in seen:
            problems.append(f"same inputs as {seen[stimulus]}")
        seen[stimulus] = f"{test} seed {seed}"
        # The corner test hits every bin alone, so a collapsed random test has to fail on its own.
        gaps = [name for name, n in bins.items() if n == 0 and not name.startswith(RANDOM_MAY_MISS)]
        if test == "mac_random_test" and gaps:
            problems.append(f"random test missed {len(gaps)} bins: {' '.join(gaps[:3])}")
        failed += bool(problems)
        total += checks
        for name, n in bins.items():
            hits[name] = hits.get(name, 0) + n
        verdict = f"FAIL: {', '.join(problems)} (see {log})" if problems else "pass"
        print(f"{test:<16} seed {seed:<6} {checks:>6} checks  coverage {coverage:5.1f}%  {verdict}")

    missed = [name for name, n in hits.items() if n == 0]
    print(f"coverage, all runs: {len(hits) - len(missed)} of {len(hits)} bins"
          + (f", missed: {', '.join(missed)}" if missed else ""))
    if failed or total == 0:
        sys.exit(f"UVM FAIL: {failed} of {len(runs)} runs failed")
    if missed:
        sys.exit("UVM FAIL: every run passed, but the bins above were never hit")
    print(f"UVM PASS - {total} checks performed in {len(runs)} runs")


main()
