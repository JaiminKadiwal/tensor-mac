"""tensor_mac_top: random tiles through the ready/valid ports, compared with NumPy.

The environment knows only the ports. Accepted input beats are collected into A and B, NumPy
computes C = A @ B, and every accepted output beat must be the next expected row. Both sides use
independent random valid/ready, from always-on to 5%, with junk on in_data_i when not valid.
Every cycle also checks the stream rules: a stalled output beat does not change, and in_ready_o and
out_valid_o do not react to in_valid_i or out_ready_i within a cycle.
Internal signals are read to prove that the corner cases were reached, plus one white-box check: the
engine never loads from an empty buffer."""
import random
from collections import deque

import numpy as np
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tmac_model import acc_w, operand, pack, params, unpack

P = params()
N, DW, K = P["N"], P["DW"], P["K"]
ACC_W = acc_w(DW, K)
PERIOD = 2 * (N - 1) + K + 3          # start + FEED and DRAIN + DONE, from docs/interfaces.md
FIRST_ROW = K + PERIOD                # first accepted beat to first row, both sides always on
# (source valid probability, receiver ready probability, tiles)
PHASES = [(1.0, 1.0, 40), (0.5, 0.5, 60), (1.0, 0.05, 40), (0.1, 1.0, 40), (0.9, 0.2, 60),
          (0.05, 0.05, 20), (1.0, 0.5, 60), (1.0, 1.0, 40)]


class Env:
    """Drives both streams for one cycle at a time and scores every handshake."""

    def __init__(self, dut, seed):
        self.dut, self.rng = dut, random.Random(seed)
        dut._log.info(f"seed {seed}")
        self.forced = deque()         # directed (a, b) steps, offered before random ones
        self.checks = self.cycle = 0
        self.cover = dict(copy_when_empty=0, done_on_last_row=0, waiting_on_last_row=0, waited=0)
        self.flush()

    def flush(self):
        self.offer = None             # (a, b) step being offered; held until accepted
        self.steps = []               # accepted steps of the tile being loaded
        self.rows = deque()           # expected (row, last), in order
        self.stalled = None           # output beat that was refused last cycle
        self.in_cycles, self.out_cycles = [], []

    def check(self, ok, msg):
        assert ok, f"cycle {self.cycle}: {msg}"
        self.checks += 1

    async def reset(self, cycles=2):
        self.dut.rst_i.value = 1
        for _ in range(cycles):       # streams stay active: reset must win over a transfer
            self.dut.in_valid_i.value = self.rng.randint(0, 1)
            self.dut.out_ready_i.value = self.rng.randint(0, 1)
            self.dut.in_data_i.value = self.rng.getrandbits(2 * N * DW)
            await RisingEdge(self.dut.clk_i)
            await Timer(1, unit="ns")
        self.dut.rst_i.value = 0
        self.dut.in_valid_i.value = 0
        self.dut.out_ready_i.value = 0
        self.flush()
        await Timer(1, unit="ns")
        self.check(int(self.dut.out_valid_o.value) == 0, "out_valid_o high after reset")
        self.check(int(self.dut.in_ready_o.value) == 1, "in_ready_o low after reset")

    async def step(self, p_in, p_out):
        """One clock cycle. Returns (input accepted, output accepted)."""
        dut, rng = self.dut, self.rng
        await Timer(1, unit="ns")
        if self.offer is None and rng.random() < p_in:
            self.offer = self.forced.popleft() if self.forced else \
                ([operand(rng, DW) for _ in range(N)], [operand(rng, DW) for _ in range(N)])
        valid = self.offer is not None
        ready = rng.random() < p_out
        lanes = self.offer[0] + self.offer[1] if valid else [operand(rng, DW) for _ in range(2 * N)]
        dut.in_data_i.value = pack(lanes, DW)

        flags = []
        for flip in (True, False):    # drive the opposite first: the flags must not react
            dut.in_valid_i.value = int(valid != flip)
            dut.out_ready_i.value = int(ready != flip)
            await Timer(1, unit="ns")
            flags.append((int(dut.in_ready_o.value), int(dut.out_valid_o.value)))
        self.check(flags[0] == flags[1], "in_ready_o or out_valid_o depends on in_valid_i or out_ready_i")
        in_ready, out_valid = flags[1]

        beat = (int(dut.out_data_o.value), int(dut.out_last_o.value)) if out_valid else None
        if self.stalled is not None:
            self.check(beat == self.stalled, "a stalled output beat changed or vanished")
        self.stalled = beat if out_valid and not ready else None

        if int(dut.load.value):
            self.check(int(dut.unused_fifo_valid.value) == 1, "engine loads a step the buffer does not have")
        done, waiting = int(dut.done.value), int(dut.c_waiting.value)
        last_leaves = out_valid == 1 and ready and beat[1] == 1
        self.cover["copy_when_empty"] += done and not out_valid
        self.cover["done_on_last_row"] += done and last_leaves
        self.cover["waiting_on_last_row"] += waiting and last_leaves
        self.cover["waited"] += waiting

        in_fire, out_fire = valid and in_ready == 1, out_valid == 1 and ready
        if out_fire:
            self.check(len(self.rows) > 0, "output beat with no result due")
            exp_row, exp_last = self.rows.popleft()
            got = unpack(beat[0], N, ACC_W)
            for j in range(N):
                self.check(got[j] == exp_row[j], f"column {j}: got {got[j]} exp {exp_row[j]}")
            self.check(beat[1] == exp_last, f"out_last_o={beat[1]} exp {exp_last}")
            self.out_cycles.append(self.cycle)
        if in_fire:
            self.steps.append(self.offer)
            self.offer = None
            self.in_cycles.append(self.cycle)
            if len(self.steps) == K:
                A = np.array([a for a, _ in self.steps], dtype=object).T     # N x K
                B = np.array([b for _, b in self.steps], dtype=object)       # K x N
                C = A.dot(B)
                for i in range(N):
                    self.rows.append(([int(x) for x in C[i]], int(i == N - 1)))
                self.steps = []
        await RisingEdge(dut.clk_i)
        self.cycle += 1
        return in_fire, out_fire

    async def run_tiles(self, tiles, p_in, p_out):
        """Send whole tiles and wait until every row is out. A deadlock fails, it does not hang."""
        beats_left, idle = tiles * K, 0
        limit = int(20 * (PERIOD + K + N) / min(p_in, p_out)) + 200
        while beats_left or self.offer or self.rows:
            in_fire, out_fire = await self.step(p_in if beats_left > (self.offer is not None) else 0, p_out)
            beats_left -= in_fire
            idle = 0 if in_fire or out_fire else idle + 1
            assert idle < limit, f"cycle {self.cycle}: no beat moved for {limit} cycles"
        for _ in range(PERIOD + N):   # nothing more may come out: step() fails on an extra beat
            await self.step(0, 1.0)


async def start(dut, seed):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    env = Env(dut, seed)
    await env.reset()
    return env


def finish(dut, env, note):
    assert env.checks > 0, "vacuous pass: no checks performed"
    dut._log.info(f"PASS - {env.checks} checks performed ({note}, N={N} DW={DW} K={K})")


@cocotb.test()
async def random_backpressure(dut):
    env = await start(dut, 11)
    for p_in, p_out, tiles in PHASES:
        await env.run_tiles(tiles, p_in, p_out)
    assert all(env.cover.values()), f"corner case never reached: {env.cover}"
    dut._log.info(f"corner cases: {env.cover}")
    finish(dut, env, f"{sum(t for *_, t in PHASES)} tiles")


@cocotb.test()
async def full_scale_results(dut):
    """Every element of A and of B at an extreme, in all four sign pairs: the largest results ACC_W
    must hold. Random operands never get there."""
    env = await start(dut, 16)
    lo, hi = -(1 << (DW - 1)), (1 << (DW - 1)) - 1
    pairs = [(lo, lo), (lo, hi), (hi, lo), (hi, hi)]
    for p_out in (1.0, 0.2):
        for a, b in pairs:
            env.forced.extend([([a] * N, [b] * N)] * K)
        await env.run_tiles(len(pairs), 1.0, p_out)
    finish(dut, env, "8 full-scale tiles")


@cocotb.test()
async def full_speed_timing(dut):
    """Both sides always on: first row on the contract cycle, then one tile every PERIOD cycles."""
    env = await start(dut, 12)
    tiles = 30
    await env.run_tiles(tiles, 1.0, 1.0)
    first_rows = env.out_cycles[::N]
    env.check(first_rows[0] - env.in_cycles[0] == FIRST_ROW,
              f"first row after {first_rows[0] - env.in_cycles[0]} cycles, exp {FIRST_ROW}")
    for t in range(1, tiles):
        env.check(first_rows[t] - first_rows[t - 1] == PERIOD,
                  f"tile {t} took {first_rows[t] - first_rows[t - 1]} cycles, exp {PERIOD}")
    for t in range(tiles):            # rows of one tile leave on consecutive cycles
        env.check(env.out_cycles[t * N + N - 1] - first_rows[t] == N - 1, f"gap inside tile {t}")
    finish(dut, env, f"tile every {PERIOD} cycles")


@cocotb.test()
async def utilization(dut):
    """Accepted input beats over cycles, measured on the ports in a steady stretch of tiles."""
    env = await start(dut, 13)
    for p_in, p_out in [(1.0, 1.0), (0.5, 1.0), (1.0, 0.1)]:
        env.in_cycles, env.out_cycles = [], []
        await env.run_tiles(60, p_in, p_out)
        lo, hi = env.out_cycles[10 * N], env.out_cycles[50 * N]       # 40 tiles apart
        beats = sum(lo <= c < hi for c in env.in_cycles)
        if p_in == p_out == 1.0:
            env.check(beats * PERIOD == K * (hi - lo), f"utilization {beats}/{hi - lo}, exp {K}/{PERIOD}")
        dut._log.info(f"utilization {100 * beats / (hi - lo):.1f}% at source {p_in:.0%}, receiver {p_out:.0%} "
                      f"(best case {100 * K / PERIOD:.1f}%)")
    finish(dut, env, "3 rates")


@cocotb.test()
async def stopped_receiver(dut):
    """Receiver never ready: exactly three tiles fit (output register, array, buffer), then the
    source is refused. When the receiver returns, all three come out intact."""
    env = await start(dut, 14)
    for _ in range(3):
        accepted = 0
        for _ in range(6 * (PERIOD + K)):
            in_fire, _ = await env.step(1.0, 0.0)
            accepted += in_fire
        env.check(accepted == 3 * K, f"{accepted} beats accepted, exp {3 * K}")
        env.check(int(dut.in_ready_o.value) == 0, "in_ready_o high with everything full")
        env.offer = None              # withdraw the refused beat and drain
        env.out_cycles = []
        await env.run_tiles(0, 1.0, 1.0)
        # the tile waiting in the array is copied as the last row leaves: 2N rows with no gap
        env.check(env.out_cycles[2 * N - 1] - env.out_cycles[0] == 2 * N - 1, "gap before the waiting tile")
    finish(dut, env, "3 stops")


@cocotb.test()
async def reset_mid_tile(dut):
    """Reset at random points drops everything; the next tiles must be clean."""
    env = await start(dut, 15)
    hit = dict(waiting=0, computing=0)
    if K > 1:
        hit["part_loaded"] = 0        # some steps of a tile are in, not all
    if N > 1:
        hit["part_sent"] = 0          # some rows of a tile are out, not all
    for _ in range(60):
        p_out = env.rng.choice([0.0, 0.1, 1.0])       # one receiver speed per round, so results pile up
        for _ in range(env.rng.randint(1, 5 * PERIOD)):
            await env.step(0.8, p_out)
        await Timer(1, unit="ns")
        hit["waiting"] += int(dut.c_waiting.value)
        hit["computing"] += int(dut.busy.value)
        if K > 1:
            hit["part_loaded"] += len(env.steps) > 0
        if N > 1:
            hit["part_sent"] += int(dut.out_valid_o.value) and int(dut.out_row.value) > 0
        await env.reset(1)
        await env.run_tiles(2, 1.0, 0.7)
    assert all(hit.values()), f"a reset case was never reached: {hit}"
    finish(dut, env, f"60 resets, landed while {hit}")
