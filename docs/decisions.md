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

Lane i of a feeder is i registers. The source supplies plain, unskewed steps; the feeder alone knows
about the wavefront. Alternatives: skewing in the source (pushes array geometry into every caller),
or one N-deep shift register per lane with taps (more registers for nothing).

## 007: `load_o` instead of `feed_en_o`

FEED lasts N + K - 1 cycles but only the first K carry real steps; the rest let the delayed lanes
empty. The controller says exactly when to present a step (`load_o`, K cycles), so the source needs
no counter of its own.

## 008: Zero padding flushes the pipe, so no reset between tiles

The M13 test reset the array before every tile because the relays keep old operands. With the
feeders padding zeros through FEED and DRAIN, every register that feeds a PE is 0 at DONE (argument in
[tile_control.md](tile_control.md#why-tiles-can-run-back-to-back-without-a-reset)). Tiles run back to
back with only the accumulator clear; the test checks 300 in a row after one reset.

## 009: N = 1 goes from FEED straight to DONE

With one PE the last operand and the last MAC are the same cycle, so DRAIN would be 0 cycles long.
An FSM that always visits DRAIN for one cycle missed its exit compare and ran the counter on. Caught
by running the controller test at N = 1.

## 010: Packed lane buses on ports

Ports carry lanes as `logic [N-1:0][W-1:0]`, not unpacked arrays. Icarus 12 compiled unpacked array
ports between two modules without an error but never connected them: the feeder outputs and the
array's `c_o` read as X one level up. The array tested alone as a top level had hidden this, because
cocotb drove its ports directly. Packed buses connect in every tool. Lanes are raw bits on ports;
the MAC declares its inputs signed.

## 011: One compile list

`rtl/files.f` holds the compile order (package first) for lint, Icarus, cocotb and the formal job.
A glob of `rtl/*.sv` is alphabetical and would compile `tmac_pkg.sv` after the modules that import it.
