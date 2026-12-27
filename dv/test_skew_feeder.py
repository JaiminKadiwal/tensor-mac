"""skew_feeder: random enable, load, data and rare resets; every lane checked every cycle against
per-lane delay-line models (lane i = i registers, fed 0 when load is low)."""
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tmac_model import operand, pack, params, unpack

P = params()
N, DW = P["N"], P["DW"]
N_CYCLES = 5000


@cocotb.test()
async def feeder_lanes(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    rng = random.Random(2)
    dut.rst_i.value = 1
    dut.en_i.value = 0
    dut.load_i.value = 0
    dut.data_i.value = 0
    await RisingEdge(dut.clk_i)
    await RisingEdge(dut.clk_i)

    delay = [[0] * i for i in range(N)]               # delay[i][0] = newest, [-1] = output
    checks = 0
    for _ in range(N_CYCLES):
        await Timer(1, unit="ns")
        en, load, rst = int(rng.random() < 0.8), int(rng.random() < 0.7), int(rng.random() < 0.01)
        data = [operand(rng, DW) for _ in range(N)]
        dut.en_i.value, dut.load_i.value, dut.rst_i.value = en, load, rst
        dut.data_i.value = pack(data, DW)
        await Timer(1, unit="ns")

        lane_in = [d if load else 0 for d in data]
        lanes_out = unpack(dut.data_o.value, N, DW)
        for i in range(N):
            exp = lane_in[0] if i == 0 else delay[i][-1]
            got = lanes_out[i]
            assert got == exp, f"lane {i}: got {got} exp {exp}"
            checks += 1

        await RisingEdge(dut.clk_i)
        for i in range(1, N):
            if rst:
                delay[i] = [0] * i
            elif en:
                delay[i] = [lane_in[i]] + delay[i][:-1]

    assert checks > 0, "vacuous pass: no checks performed"
    dut._log.info(f"PASS - {checks} checks performed (N={N} DW={DW})")
