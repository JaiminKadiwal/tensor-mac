"""tile_engine: back-to-back random tiles with no reset between them, random idle gaps, junk on
the operand ports whenever load_o is low, and start pulses while busy (must be ignored).
Checks per tile: c_o == A @ B (NumPy) on the done cycle, done exactly 2 + 2(N-1) + K cycles after
the accepted start, step 0 loaded in the start cycle itself, exactly K load cycles, and c_o still holding the tile until the next start."""
import random

import numpy as np
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tmac_model import acc_w, operand, pack, params, tile_latency, unpack

P = params()
N, DW, K = P["N"], P["DW"], P["K"]
LAT = tile_latency(N, K)
ACC_W = acc_w(DW, K)
N_TILES = 300


def read_c(dut):
    flat = unpack(dut.c_o.value, N * N, ACC_W)     # c_o[r][c] is lane r*N + c
    return np.array([[flat[r * N + c] for c in range(N)] for r in range(N)], dtype=object)


def junk(rng):
    return pack([operand(rng, DW) for _ in range(N)], DW)


@cocotb.test()
async def tiles_back_to_back(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    rng = random.Random(3)
    dut.rst_i.value = 1
    dut.start_i.value = 0
    dut.a_col_i.value = 0
    dut.b_row_i.value = 0
    await RisingEdge(dut.clk_i)
    await RisingEdge(dut.clk_i)
    dut.rst_i.value = 0                                # the only reset in the whole run

    checks = 0
    prev_c = None                                      # last finished tile, must hold while idle
    for tile in range(N_TILES):
        A = np.array([[operand(rng, DW) for _ in range(K)] for _ in range(N)], dtype=object)
        B = np.array([[operand(rng, DW) for _ in range(N)] for _ in range(K)], dtype=object)
        C = A.dot(B)

        # idle gap, then start; the finished tile must hold through both
        for gap in range(rng.randint(0, 3) + 1):
            await Timer(1, unit="ns")
            assert int(dut.busy_o.value) == 0
            dut.a_col_i.value = junk(rng)              # junk: load_o is low
            dut.b_row_i.value = junk(rng)
            dut.start_i.value = 0
            await Timer(1, unit="ns")
            if prev_c is not None:
                assert (read_c(dut) == prev_c).all(), "result not held while idle"
                checks += 1
            await RisingEdge(dut.clk_i)

        await Timer(1, unit="ns")
        dut.start_i.value = 1                          # accepted: busy_o is 0 this cycle
        dut.a_col_i.value = pack([int(A[i, 0]) for i in range(N)], DW)
        dut.b_row_i.value = pack([int(B[0, j]) for j in range(N)], DW)
        await Timer(1, unit="ns")
        assert int(dut.load_o.value) == 1, "step 0 not taken in the start cycle"
        checks += 1
        await RisingEdge(dut.clk_i)

        k = loads = 1
        for cycle in range(1, LAT + 2):
            await Timer(1, unit="ns")
            dut.start_i.value = int(rng.random() < 0.2)   # must be ignored while busy
            await Timer(1, unit="ns")
            if int(dut.load_o.value):
                dut.a_col_i.value = pack([int(A[i, k]) for i in range(N)], DW)
                dut.b_row_i.value = pack([int(B[k, j]) for j in range(N)], DW)
                k += 1
                loads += 1
            else:
                dut.a_col_i.value = junk(rng)
                dut.b_row_i.value = junk(rng)
            done = int(dut.done_o.value)
            assert done == int(cycle == LAT + 1), f"done_o={done} on cycle {cycle}, exp cycle {LAT + 1}"
            checks += 1
            if done:
                got = read_c(dut)
                for r in range(N):
                    for c in range(N):
                        assert got[r, c] == C[r, c], f"tile {tile}: C[{r}][{c}] got {got[r, c]} exp {C[r, c]}"
                        checks += 1
            await RisingEdge(dut.clk_i)

        assert loads == K, f"{loads} load cycles, exp {K}"
        checks += 1
        prev_c = C
        await Timer(1, unit="ns")
        dut.start_i.value = 0

    assert checks > 0, "vacuous pass: no checks performed"
    dut._log.info(f"PASS - {checks} checks performed ({N_TILES} tiles, N={N} DW={DW} K={K})")
