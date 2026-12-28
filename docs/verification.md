# Verification

Every block is checked against a model written separately from the RTL, with a printed check count
(a pass with 0 checks fails). `make` reproduces the results table; the
mutants were applied by hand.

## Results

| Block | How | Sizes (N/DW/K) | Result |
|---|---|---|---|
| `mac` | SV testbench: signed corners, accumulate over K, clear while enabled | -/8/8 | 17 checks |
| `mac` | cocotb, constrained random vs a Python model | -/8/8 | 10,000 checks, 0 mismatches |
| `mac` | formal: accumulator never overflows (shadow accumulator + magnitude-vs-depth invariant) | -/8/8 | proven, k-induction |
| `pe` | cocotb vs a two-chain model (MAC contract + relay contract) | -/8/8 | 10,000 checks |
| `systolic_array` | cocotb, hand-skewed tiles vs NumPy | 2/8/8, 3/8/4 | 2,000 and 4,500 checks |
| `ctrl` | cocotb, random starts (also while busy) and resets vs a contract model, 5 outputs every cycle | 2/-/8, 1/-/3, 3/-/4 | 25,000 checks each |
| `skew_feeder` | cocotb, random enable/load/data/reset vs per-lane delay models | 2/8/-, 4/16/- | 10,000 and 20,000 checks |
| `tile_engine` | cocotb, 300 back-to-back tiles after one reset vs NumPy, junk on ports when not loading, starts while busy, result hold, exact latency | 2/8/8, 1/8/3, 3/8/4, 4/16/4 | 5,540 / 2,543 / 6,467 / 9,163 checks |
| `fifo` | cocotb, random push/pop vs a Python deque, flags and oldest word checked every cycle, resets mid-traffic | DEPTH 10, 1, 8 | 38,344 / 36,027 / 38,332 checks |
| `fifo` | SymbiYosys, k-induction: every word leaves intact and in order, never more than DEPTH stored; covers show full and full-then-empty are reachable | DEPTH 10, 8, 1 (covers at 10) | proven for all time |
| `tensor_mac_top` | cocotb, random valid/ready on both streams vs NumPy, stopped receiver, resets mid-tile, full-scale results in all four sign pairs, exact full-speed timing, utilization | 2/8/8, 1/8/3, 2/8/1, 3/8/4, 4/8/8, 4/16/4 | 38,214 / 16,218 / 19,874 / 38,990 / 62,327 / 51,306 checks |

The model for `ctrl` counts cycles since the start, from the table in
[tile_control.md](tile_control.md), and never looks at the RTL's states.

## Do the tests have teeth?

Deliberately broken RTL, each run against the test that should catch it:

| Mutant | Caught by | How it failed |
|---|---|---|
| `mac`: clear/enable priority swapped | `test_mac` | mismatch |
| `mac`: `signed` removed | `test_mac` | mismatch on negative operands |
| `mac`: accumulate feedback deleted | `test_mac` | mismatch |
| `mac`: ACC_W one bit narrower | formal | counterexample: eight (-128) x (-128) |
| `ctrl`: clear for all of IDLE (the first draft) | `test_tile_engine` | result not held while idle |
| `ctrl`: N = 1 always visits DRAIN | `test_ctrl` N=1 | `en_o` still high after the tile |
| `ctrl`: `load_o` one cycle too long | `test_tile_engine` | test tried to load a (K+1)th step |
| `skew_feeder`: every lane delayed 1 cycle | `test_tile_engine` N=3 | wrong C |
| `skew_feeder`: no zero padding | `test_tile_engine` | wrong C (operands fed twice) |
| top: start ignores a waiting result | `test_tensor_mac_top` | wrong C |
| top: start before all K steps are in | `test_tensor_mac_top` | engine loads a step the buffer doesn't have |
| top: start only when the output register is empty | `test_tensor_mac_top` | a result never has to wait: corner case not reached |
| top: copy overwrites unsent rows | `test_tensor_mac_top` | stalled beat changed |
| top: output register counted free on any row | `test_tensor_mac_top` | wrong C |
| top: output register counted free one cycle late | `test_tensor_mac_top` | gap before the waiting tile |
| top: waiting flag never set | `test_tensor_mac_top` | wrong C |
| top: row counter not reset on copy | `test_tensor_mac_top` | wrong `out_last_o` |
| top: A and B halves swapped | `test_tensor_mac_top` | wrong C |
| top: rows don't shift | `test_tensor_mac_top` | wrong C |
| top: valid drops after one row | `test_tensor_mac_top` | wrong C |
| top: last flag one row early | `test_tensor_mac_top` | wrong `out_last_o` |
| top: `in_ready_o` depends on `out_ready_i` | `test_tensor_mac_top` | `in_ready_o` low after reset |
| top: reset keeps the waiting flag | `test_tensor_mac_top` | extra output beat |
| top: reset keeps `out_valid_o` | `test_tensor_mac_top` | `out_valid_o` high after reset |
| `fifo`: accepts a push when full | `test_fifo`, `test_tensor_mac_top` | `in_ready_o` high when full |
| `fifo`: reset keeps the count | `test_fifo`, `test_tensor_mac_top` | `in_ready_o` low after reset |
| `fifo`: read pointer never wraps | formal | counterexample |

Removing `!busy` from the start rule changes nothing, because `ctrl` already ignores a start while busy.
It stays in the RTL to state the rule.

## FPGA build

`tensor_mac_top` placed and routed for the Cmod A7-35T part, `xc7a35tcpg236-1` (speed grade -1), with
Vivado 2026.1, default settings, by `scripts/build.tcl`. Fmax is the tightest clock period, in 0.1 ns steps,
that met setup, hold and pulse width after route; the next three steps down all failed.

| N / DW / K | Period | Fmax | Setup slack | LUT (of which RAM) | FF | DSP | BRAM |
|---|---|---|---|---|---|---|---|
| 2/8/8 | 8.4 ns | 119.0 MHz | 0.298 ns | 451 (22) | 219 | 0 | 0 |
| 4/8/8 | 8.3 ns | 120.5 MHz | 0.014 ns | 1596 (44) | 916 | 0 | 0 |
| 4/16/4 | 6.6 ns | 151.5 MHz | 0.033 ns | 464 (86) | 737 | 16 | 0 |

**What these numbers are not.** The build is out of context, with no pads: at N = 4 the top has more
port bits (147 and 271) than the package has I/O pins (106), and 2/8/8 (77) is built the same way so the sizes
compare. Only register-to-register paths are timed. Paths from input ports, including `rst_i`, and to output
ports are not timed. Nothing ran on the board.

**Worst path, the same at all three sizes:** FIFO read pointer, through the buffer read and the `load_o` gate
in the feeder, into the multiplier of PE(0,0). Lane 0 has no register on the way. At DW = 8 the path ends in the
accumulator (8.29 ns of delay at 4/8/8, half of it wiring). At DW = 16 it ends at the DSP input: 2.88 ns to get
there, and the rest of the period is the DSP's own setup time, because the multiply and the add both happen
before its first register.

**Where the logic went:**

- Multipliers: LUTs at DW = 8, one DSP48E1 per PE at DW = 16. That is Vivado's own choice; the RTL has no
  attributes. It is why the 16-bit design uses fewer LUTs and runs faster.
- Operand buffer: LUT RAM. No block RAM.
- Flip-flops: at DW = 8 the count is exactly what the RTL describes, less the relays on the east and south
  edges that nothing reads. At DW = 16 the accumulators and most operand relays sit inside the DSPs, so the FF
  column doesn't count them.
- No latches, no critical warnings, no unconstrained internal paths, no routing errors: the script stops if it finds one.
  Every port gets a missing I/O delay warning, as expected out of context.

## How to run

```bash
make                    # lint, SV testbench, every cocotb run, formal
make cocotb             # just the cocotb runs listed in COCOTB_RUNS
cd dv && MODULE=test_tile_engine TOPLEVEL=tile_engine PARAMS=N=3,K=4 python sim.py
```

The FPGA build, from a shell with `vivado` on the path (about 30 minutes for all three sizes):

```bash
mkdir build && cd build
vivado -mode batch -source ../scripts/build.tcl                   # all three sizes
vivado -mode batch -source ../scripts/build.tcl -tclargs 4 8 8    # one size: N DW K
```

It writes `build/results.md`, and per size every period tried (`runs.csv`) with its reports.

`PARAMS` sets the RTL parameters (through `dv/sim.py`) and the Python model's sizes (through
`dv/tmac_model.py`) from the same string, so the two can't disagree.
