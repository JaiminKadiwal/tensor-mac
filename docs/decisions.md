# Design decisions

Short notes on the choices and why. Newest at the bottom.

## 001: Output-stationary dataflow

Each PE keeps its own C[i][j]; A and B move. The accumulator that stays put is exactly the verified
`mac`, so the array is a grid of a proven cell: wiring and timing, no new arithmetic. Only DW-bit
operands cross between cells. Cost vs weight-stationary: B is re-fetched for every tile instead of
pinned and reused, which matters when the same weights serve a large batch. WS is the planned
comparison.

## 002: Accumulator width from the worst case

`ACC_W = 2DW + ceil(log2 K)`, derived from K worst-case products (see [arch.md](arch.md#number-formats)),
as a `localparam`. A free parameter could be set one bit short and silently wrap on the worst input.
Proven by k-induction; narrowing it by one bit makes the proof fail with eight (-128) x (-128) products.

## 003: No handshake inside the array

Every operand's arrival cycle is fixed by the skew, so cells never need to stall on their own. One
global enable freezes the whole grid. Flow control belongs at the edge (M15).

## 004: Sizes are parameters, formulas live in a package

N, DW, K stay module parameters so each instance can be elaborated at its own size (the regression
runs 4 sizes, and fpga-gpu uses N = 4, DW = 16, K = 4). `tmac_pkg` holds what is derived from them
(`acc_w`, `tile_latency`, `cnt_w`) and the controller's state type. Before this, the ACC_W formula
was copied in 6 places and the copies had drifted (two Python models lacked the K <= 1 case).
Package functions assign to their own name instead of using `return`: Yosys 0.52 rejects `return`.

## 005: Clear on the accepted start, not in IDLE

`mac` gives clear priority over accumulate, so clearing in FEED cycle 0 would drop PE(0,0)'s first
product. The first `ctrl` draft cleared for all of IDLE, which wiped the result one cycle after DONE.
Now `clear_o` fires only on the cycle `start_i` is taken (`en_o` is 0 then). Result: `c_o` holds from
DONE until the next start, at no cost.

## 006: Skew with a delay line per lane

Lane i of a feeder is 1 + i registers: an edge register (016), then i of skew. The source supplies plain,
unskewed steps; the feeder alone knows about the wavefront. Alternatives: skewing in the source (pushes array geometry into every caller),
or one N-deep shift register per lane with taps (more registers for nothing).

## 007: `load_o` instead of `feed_en_o`

FEED lasts N + K - 1 cycles but only the first K - 1 carry real steps (step 0 comes in the start
cycle, 016); the rest let the delayed lanes empty. The controller says exactly when to present a step
(`load_o`, K cycles), so the source needs no counter of its own.

## 008: Zero padding flushes the pipe, so no reset between tiles

The M13 test reset the array before every tile because the relays keep old operands. With the
feeders padding zeros through FEED and DRAIN, every register that feeds a PE is 0 at DONE (argument in
[tile_control.md](tile_control.md#why-tiles-can-run-back-to-back-without-a-reset)). Tiles run back to
back with only the accumulator clear; the test checks 300 in a row after one reset.

## 009: N = 1 goes from FEED straight to DONE (replaced by 016)

With one PE the last operand and the last MAC are the same cycle, so DRAIN would be 0 cycles long.
An FSM that always visits DRAIN for one cycle missed its exit compare and ran the counter on. Caught
by running the controller test at N = 1. Since 016, DRAIN is N cycles, so N = 1 drains for one cycle like any
other size and the special case is gone.

## 010: Packed lane buses on ports

Ports carry lanes as `logic [N-1:0][W-1:0]`, not unpacked arrays. Icarus 12 compiled unpacked array
ports between two modules without an error but never connected them: the feeder outputs and the
array's `c_o` read as X one level up. The array tested alone as a top level had hidden this, because
cocotb drove its ports directly. Packed buses connect in every tool. Lanes are raw bits on ports;
the MAC declares its inputs signed.

## 011: One compile list

`rtl/files.f` holds the compile order (package first) for lint, Icarus, cocotb and the formal job.
A glob of `rtl/*.sv` is alphabetical and would compile `tmac_pkg.sv` after the modules that import it.

## 012: Buffer all K input steps before a tile starts

`tile_engine` takes one step on each of K consecutive `load_o` cycles and cannot wait for a late one.
The stream top level stores the steps in a FIFO and starts a tile only when all K are inside.
Alternative: a stall that freezes the controller, feeders and array together. That needs no storage and
starts on the first step, but it changes the verified controller and lets the source's valid drive every
PE enable in the same cycle. Cost of the buffer: K x 2 x N x DW bits (512 at N = 4, K = 8, DW = 8) and
the wait for the last step before a tile starts. Lane 0 first went from the FIFO read straight into
the first PE's multiplier with no register between, and that path set Fmax at every size built. Decision 016
fixed it.

## 013: Copy the result to an output register

At DONE the stream top level copies `c_o` into an output register, and the next tile can run while that
register is sent. If the register is still full at DONE, the result stays in the array and the next start
waits until the copy is made, so a stopped receiver loses nothing. Alternative: send straight from the
array and start the next tile only when the last row is taken. That needs no storage, but at N = 4, K = 8
with one row per cycle a tile takes 19 cycles instead of 17. Cost of the copy: N x N x ACC_W flip-flops
(304 at that size) and a register-full flag.

## 014: One step per input beat, one row per output beat

An input beat is one operand step k: column k of A in the low half, row k of B in the high half
(2 x N x DW bits), k = 0 first. An output beat is one row of C (N x ACC_W bits), row 0 first, with a last
flag on row N-1. The array then sets the pace: a tile takes 2(N-1) + K + 3 cycles, always more than the N
output beats. Alternative: one number per beat. The ports would be narrow, but at N = 4, K = 8 the 64
input beats would make a tile take 64 cycles instead of 17. Cost: the buses are too wide for the Cmod A7
pins, so running on the board needs a wrapper that supplies data on the chip. The Vivado numbers are built
out of context, without one.

## 015: Utilization is measured in the testbench

Each PE does K real multiplies per tile, so the best case is K / (2(N-1) + K + 3): 47% at N = 4, K = 8 and
78% at K = 32. The test measures it from the ports as accepted input beats over total cycles, since one
beat is one useful step. Alternative: counters in the RTL, which cost 64 flip-flops, extra ports and more
to verify. An FPGA wrapper can count the same beats on the board.

## 016: Register the operands at the array edge and the product in the MAC

The first FPGA build reached 120.5 MHz at N = 4, K = 8, DW = 8. The buffer read, the `load_o` gate, the
multiply and the add all shared one cycle in PE(0,0). Two registers split that path:

- One on every operand after the gate, as the first stage of each feeder lane. `load_o` comes one cycle
  earlier to make up for it, so it adds no cycles.
- One on the product inside the MAC, which with `use_dsp` puts the whole MAC in a DSP48. This adds one cycle
  per tile.

Fmax went to 277.8 MHz. A tile takes 17 cycles instead of 16, so tiles per second go up 2.2 times and
utilization falls from 50% to 47%. LUTs drop from 1596 to 440 and flip-flops from 916 to 596, for one DSP per PE
(16 of the 90 on the part).

Alternatives, from one-off runs at the same size in 0.2 ns steps, not kept in the repo: the DSP alone
reached 147.1 MHz and the operand register alone 138.9 MHz, so it takes both. Registering the FIFO output did
not help, because the path then started at the `load_o` gate.
