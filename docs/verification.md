# Verification

Every block is checked against a model written separately from the RTL, with a printed check count
(a pass with 0 checks fails). `make` reproduces everything below.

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

## How to run

```bash
make                    # lint, SV testbench, every cocotb run, formal
make cocotb             # just the cocotb runs listed in COCOTB_RUNS
cd dv && MODULE=test_tile_engine TOPLEVEL=tile_engine PARAMS=N=3,K=4 python sim.py
```

`PARAMS` sets the RTL parameters (through `dv/sim.py`) and the Python model's sizes (through
`dv/tmac_model.py`) from the same string, so the two can't disagree.
