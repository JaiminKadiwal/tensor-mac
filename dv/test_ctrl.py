"""ctrl: random start pulses (also while busy) and rare resets, every output checked every cycle
against a model written from the cycle contract in docs/tile_control.md, not from the RTL's states."""
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tmac_model import params, tile_latency

P = params()
N, K = P["N"], P["K"]
LAT = tile_latency(N, K)
N_CYCLES = 5000


class CtrlModel:
    """t = cycles since the first FEED cycle, or None when idle."""

    def __init__(self):
        self.t = None

    def outputs(self, start):
        if self.t is None:
            return dict(clear_o=int(start), en_o=0, load_o=int(start), done_o=0, busy_o=0)
        return dict(clear_o=0, en_o=int(self.t < LAT), load_o=int(self.t < K - 1),
                    done_o=int(self.t == LAT), busy_o=1)

    def step(self, start, rst):
        if rst:
            self.t = None
        elif self.t is None:
            self.t = 0 if start else None
        else:
            self.t = self.t + 1 if self.t < LAT else None


@cocotb.test()
async def ctrl_contract(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    rng = random.Random(1)
    dut.rst_i.value = 1
    dut.start_i.value = 0
    await RisingEdge(dut.clk_i)
    await RisingEdge(dut.clk_i)

    model = CtrlModel()
    checks = tiles = 0
    for _ in range(N_CYCLES):
        await Timer(1, unit="ns")                      # off the edge: drive, settle, sample
        start = int(rng.random() < 0.3)
        rst = int(rng.random() < 0.01)
        dut.start_i.value = start
        dut.rst_i.value = rst
        await Timer(1, unit="ns")
        exp = model.outputs(start)
        for name, value in exp.items():
            got = int(getattr(dut, name).value)
            assert got == value, f"t={model.t} start={start}: {name} got {got} exp {value}"
            checks += 1
        tiles += exp["done_o"]
        await RisingEdge(dut.clk_i)
        model.step(start, rst)

    assert checks > 0 and tiles > 0, "vacuous pass: no checks or no finished tiles"
    dut._log.info(f"PASS - {checks} checks performed ({tiles} tiles, N={N} K={K})")
