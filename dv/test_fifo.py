"""fifo: constrained-random scoreboard against a Python deque.
Each cycle: random push and pop requests, and now and then a reset in the middle of traffic. Checks: ready means
"fewer than DEPTH words stored", valid means "not empty", neither moves when the other side's
handshake input changes mid-cycle, and the oldest word is on out_data_o whenever valid is high."""
import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tmac_model import params

P = params(WIDTH=8, DEPTH=10)
WIDTH, DEPTH = P["WIDTH"], P["DEPTH"]
# (push probability, pop probability): fill, drain, balanced, both always on
PHASES = [(0.9, 0.2), (0.2, 0.9), (0.6, 0.6), (1.0, 1.0)]
CYCLES = 2000


@cocotb.test()
async def scoreboard(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    rng = random.Random(7)
    dut._log.info("seed 7")
    dut.rst_i.value = 1
    dut.in_valid_i.value = 0
    dut.out_ready_i.value = 0
    dut.in_data_i.value = 0
    await RisingEdge(dut.clk_i)
    await RisingEdge(dut.clk_i)

    model = deque()
    checks = full = empty = resets = cycle = 0
    for p_push, p_pop in PHASES:
        for _ in range(CYCLES):
            cycle += 1
            await Timer(1, unit="ns")
            rst = rng.random() < 0.005
            dut.rst_i.value = int(rst)
            push, pop = rng.random() < p_push, rng.random() < p_pop
            word = rng.randrange(1 << WIDTH)
            for flip in (True, False):                 # drive the opposite first: flags must not react
                dut.in_valid_i.value = int(push != flip)
                dut.out_ready_i.value = int(pop != flip)
                dut.in_data_i.value = word
                await Timer(1, unit="ns")
                assert int(dut.in_ready_o.value) == int(len(model) < DEPTH), f"cycle {cycle}: in_ready_o, {len(model)} stored"
                assert int(dut.out_valid_o.value) == int(len(model) > 0), f"cycle {cycle}: out_valid_o, {len(model)} stored"
                checks += 2
            full += len(model) == DEPTH
            empty += len(model) == 0
            accepted = push and len(model) < DEPTH
            if model:
                got = int(dut.out_data_o.value)
                assert got == model[0], f"cycle {cycle}: got {got} exp {model[0]}"
                checks += 1
                if pop:
                    model.popleft()
            if accepted:
                model.append(word)
            if rst:                                    # reset wins over the push and the pop
                resets += len(model) > 0
                model.clear()
            await RisingEdge(dut.clk_i)

    assert full and empty and resets, "never reached full, empty, or a reset with words stored"
    assert checks > 0, "vacuous pass: no checks performed"
    dut._log.info(f"PASS - {checks} checks performed (DEPTH={DEPTH}, {full} full cycles, {empty} empty cycles)")
