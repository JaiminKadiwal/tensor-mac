"""cocotb runner: builds the RTL in rtl/files.f order with Icarus and runs dv/test_<MODULE>.py (used by `make cocotb`)."""
import os
import sys
from pathlib import Path

from cocotb_tools.runner import get_results, get_runner

HERE = Path(__file__).resolve().parent
module = os.environ["MODULE"]
toplevel = os.environ.get("TOPLEVEL", module.removeprefix("test_"))

ROOT = HERE.parent
# Compile order comes from rtl/files.f (packages first); skip comments and blank lines.
sources = [ROOT / line.strip() for line in (ROOT / "rtl" / "files.f").read_text().splitlines()
           if line.strip() and not line.strip().startswith("#")]

# PARAMS="N=3,K=4" overrides the toplevel's parameters; the test reads the same variable.
parameters = {}
for item in filter(None, os.environ.get("PARAMS", "").split(",")):
    name, value = item.split("=")
    parameters[name.strip()] = int(value)

runner = get_runner("icarus")
runner.build(sources=sources, hdl_toplevel=toplevel, parameters=parameters,
             build_dir=HERE / "sim_build", timescale=("1ns", "1ps"), always=True)
results = runner.test(hdl_toplevel=toplevel, test_module=module, timescale=("1ns", "1ps"))
_, failed = get_results(results)
sys.exit(1 if failed else 0)
