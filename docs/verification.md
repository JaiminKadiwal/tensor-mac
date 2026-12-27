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

## How to run

```bash
make                    # lint, SV testbench, every cocotb run, formal
make cocotb             # just the cocotb runs listed in COCOTB_RUNS
cd dv && MODULE=test_tile_engine TOPLEVEL=tile_engine PARAMS=N=3,K=4 python sim.py
```

`PARAMS` sets the RTL parameters (through `dv/sim.py`) and the Python model's sizes (through
`dv/tmac_model.py`) from the same string, so the two can't disagree.
