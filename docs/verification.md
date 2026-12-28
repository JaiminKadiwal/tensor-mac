# Verification

Every block is checked against a model written separately from the RTL, with a printed check count
(a pass with 0 checks fails). `make` reproduces the results table except the UVM row, which needs Vivado; the
mutants were applied by hand.

## Results

| Block | How | Sizes (N/DW/K) | Result |
|---|---|---|---|
| `mac` | SV testbench: signed corners, accumulate over K, clear while enabled | -/8/8 | 18 checks |
| `mac` | cocotb, constrained random vs a Python model | -/8/8 | 10,000 checks, 0 mismatches |
| `mac` | formal: accumulator never overflows for up to K non-zero products per clear, with any number of zero products around them (shadow accumulator + magnitude-vs-depth invariant); a cover shows the worst-case sum is reachable | -/8/8 | proven, k-induction |
| `mac` | UVM: random test on 5 seeds and a directed corner test, `acc_o` vs a model on every clock. Local only, not in CI: see [UVM bench](#uvm-bench-for-the-mac) | -/8/8 | 100,384 checks, 57 of 57 coverage bins |
| `pe` | cocotb vs a two-chain model (MAC contract + relay contract) | -/8/8 | 10,000 checks |
| `systolic_array` | cocotb, hand-skewed tiles vs NumPy | 2/8/8, 3/8/4 | 2,000 and 4,500 checks |
| `ctrl` | cocotb, random starts (also while busy) and resets vs a contract model, 5 outputs every cycle | 2/-/8, 1/-/3, 3/-/4 | 25,000 checks each |
| `skew_feeder` | cocotb, random enable/load/data/reset vs per-lane delay models | 2/8/-, 4/16/- | 10,000 and 20,000 checks |
| `tile_engine` | cocotb, 300 back-to-back tiles after one reset vs NumPy, junk on ports when not loading, starts while busy, result hold, exact latency | 2/8/8, 1/8/3, 3/8/4, 4/16/4 | 6,122 / 3,151 / 7,082 / 9,750 checks |
| `fifo` | cocotb, random push/pop vs a Python deque, flags and oldest word checked every cycle, resets mid-traffic | DEPTH 10, 1, 8 | 38,344 / 36,027 / 38,332 checks |
| `fifo` | SymbiYosys, k-induction: every word leaves intact and in order, never more than DEPTH stored; covers show full and full-then-empty are reachable | DEPTH 10, 8, 1 (covers at 10) | proven for all time |
| `tensor_mac_top` | cocotb, random valid/ready on both streams vs NumPy, stopped receiver, resets mid-tile, full-scale results in all four sign pairs, exact full-speed timing, utilization | 2/8/8, 1/8/3, 2/8/1, 3/8/4, 4/8/8, 4/16/4 | 39,041 / 17,108 / 21,736 / 39,037 / 62,357 / 51,118 checks |

The model for `ctrl` counts cycles since the start, from the table in
[tile_control.md](tile_control.md), and never looks at the RTL's states.

## Do the tests have teeth?

Deliberately broken RTL, each run against the test that should catch it:

| Mutant | Caught by | How it failed |
|---|---|---|
| `mac`: clear/enable priority swapped | `test_mac` | mismatch |
| `mac`: `signed` removed | `test_mac` | mismatch on negative operands |
| `mac`: accumulate feedback deleted | `test_mac` | mismatch |
| `mac`: clear keeps the product in flight | `test_mac` | accumulator not 0 after clear |
| `mac`: product register ignores the enable | `test_mac` | mismatch after a pause |
| `mac`: product register bypassed | `test_mac` | product one cycle early |
| `mac`: ACC_W one bit narrower | formal, UVM corner test | counterexample: eight (-128) x (-128) |
| `ctrl`: clear for all of IDLE (the first draft) | `test_tile_engine` | result not held while idle |
| `ctrl`: N = 1 skips DRAIN | `test_ctrl` N=1 | `en_o` low one cycle early |
| `ctrl`: tile one cycle too short | `test_ctrl`, `test_tile_engine` | `en_o` low, `done_o` high one cycle early |
| `ctrl`: no `load_o` with the start | `test_ctrl`, `test_tile_engine` | step 0 not taken |
| `ctrl`: `load_o` one cycle too long | `test_tile_engine` | test tried to load a (K+1)th step |
| `skew_feeder`: every lane delayed 1 more cycle | `test_skew_feeder`, `test_tile_engine` | wrong C |
| `skew_feeder`: no zero padding | `test_skew_feeder`, `test_tile_engine` | wrong C (operands fed twice) |
| engine: feeders not enabled in the start cycle | `test_tile_engine` | wrong C (step 0 lost) |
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

The UVM bench was also run against nine broken MACs: the seven above, plus one where the enable beats the reset
and one where the reset keeps the product in flight. It catches all nine. The corner test alone catches each of
them. The random test misses one, the narrow accumulator, because it never reaches a full-scale sum.

## UVM bench for the MAC

`dv/uvm/` holds a UVM 1.2 bench for `mac.sv` at DW = 8, K = 8. It runs in Vivado's simulator, xsim. GitHub's
machines don't have Vivado, so **CI does not run it**: the numbers here come from local runs with Vivado 2026.1.

```
test > env > agent:  sequence -> sequencer -> driver -> mac_if -> MAC
                                              monitor <- mac_if
             monitor -> scoreboard (model, compares acc_o)
             monitor -> coverage   (57 bins)
```

- **Transaction:** one clock of `rst`, `clear`, `en`, `a`, `b`.
- **Timing:** a clocking block samples just before the rising edge and drives 1 ns after it. One sample holds the
  inputs the edge is about to take and the `acc_o` left by earlier edges, so the scoreboard compares first and
  then steps its model.
- **Model:** written from [interfaces.md](interfaces.md). An enabled edge adds the waiting product to the sum, then
  the new product waits. Clear or reset empties both.
- **Legal inputs:** at most K non-zero products between clears. The sequences keep to it and the scoreboard reports
  an error if one doesn't.

| Test | Seeds | Checks per run | Bins hit per run |
|---|---|---|---|
| `mac_corner_test`: every operand pair class, pauses, all control mixes, clear and reset after 0, 1, 4 and 8 products, both extreme sums | fixed list | 349 | 57 of 57 |
| `mac_random_test`: 20,000 weighted random clocks | 1 to 5 | 20,007 | 53 to 55 of 57 |

| Coverage group | Bins |
|---|---|
| `a` class x `b` class (-128, negative, 0, positive, 127), on edges that take them | 25 |
| all 8 mixes of reset, clear and enable x product in flight or not | 16 |
| pause of 1, 2 to 3, or 4 or more clocks x product in flight or not | 6 |
| non-zero products so far (0, 1, 2 to 7, 8) x stopped by clear or reset | 8 |
| `acc_o` at 131,072 and at -130,048, the largest and smallest legal sums | 2 |

No random seed reached either extreme sum, which needs eight extreme operand pairs in a row. Those two bins come
only from the corner test. The other bins a random seed misses all need reset and clear on the same clock, which is
rare at the random test's weights.

xsim can exit 0 after a `UVM_ERROR`, so `run.py` reads each log. A run fails on a compile error, any `UVM_ERROR`
or `UVM_FATAL`, a missing report, 0 checks, the wrong test, or two runs with the same inputs. `make uvm` also
fails if no run hits a bin, or if one random seed misses anything beyond the bins named above. The first five
and those two coverage failures were each provoked on purpose and returned a failure. xsim's own bin report
needs a paid Vivado licence, so the bench prints a count per bin, and the run fails if those counts disagree
with the covergroups.

## FPGA build

`tensor_mac_top` placed and routed for the Cmod A7-35T part, `xc7a35tcpg236-1` (speed grade -1), with
Vivado 2026.1, default settings, by `scripts/build.tcl`. Fmax is the tightest clock period, in 0.1 ns steps,
that met setup, hold and pulse width after route; the next three steps down all failed.
Place and route is not monotonic: some looser periods failed too (4/16/4 missed 4.3 ns by 0.83 ns, then met 4.2
and 4.1), so read each Fmax as the best of the periods tried.

| N / DW / K | Period | Fmax | Setup slack | LUT (of which RAM) | FF | DSP | BRAM |
|---|---|---|---|---|---|---|---|
| 2/8/8 | 3.2 ns | 312.5 MHz | 0.000 ns | 155 (22) | 159 | 4 | 0 |
| 4/8/8 | 3.6 ns | 277.8 MHz | 0.046 ns | 440 (44) | 596 | 16 | 0 |
| 4/16/4 | 4.1 ns | 243.9 MHz | 0.017 ns | 555 (86) | 1105 | 16 | 0 |

Before the MAC was pipelined (decision 016) the same three sizes reached 119.0, 120.5 and 151.5 MHz.

**What these numbers are not.** The build is out of context, with no pads: at N = 4 the top has more
port bits (147 and 271) than the package has I/O pins (106), and 2/8/8 (77) is built the same way so the sizes
compare. Only register-to-register paths are timed. Paths from input ports, including `rst_i`, and to output
ports are not timed. The clock tree delay is estimated and no jitter from an on-chip clock source is included,
so expect a real build to be somewhat slower. Nothing ran on the board.

**Worst path:** at every size it ends at the operand registers after the `load_o` gate. About three quarters of
the delay is wiring, and the multiplier is no longer on it.

- 4/8/8: controller step counter, through the `load_o` logic and the gate, to an operand register (3.41 ns).
- 4/16/4: the same counter, through the `load_o` logic, to the enable of an operand register inside a DSP. That
  enable drives 436 loads, and its last wire alone takes 1.37 ns.
- 2/8/8: FIFO read pointer, through the buffer read and the gate, to an operand register (2.94 ns).

**Where the logic went:**

- MACs: one DSP48E1 per PE at every size, asked for with `use_dsp` in `mac.sv`. The product register and the
  accumulator sit inside it.
- Operand buffer: LUT RAM. No block RAM.
- Flip-flops: the FF column doesn't count registers inside the DSPs. Vivado also copies some operand registers out
  of the DSPs to shorten wires.
- The counts depend on the period, LUTs most of all: 4/8/8 takes 264 LUTs at 5.0 ns and 440 at 3.6 ns. The table
  gives the counts at the Fmax period.
- No latches, no critical warnings, no unconstrained internal paths and no routing errors, and every output register
  bit and one DSP per PE are present: the script stops if any of these fails. Every port gets a missing I/O delay
  warning, as expected out of context.

## How to run

```bash
make                    # lint, SV testbench, every cocotb run, formal
make cocotb             # just the cocotb runs listed in COCOTB_RUNS
cd dv && MODULE=test_tile_engine TOPLEVEL=tile_engine PARAMS=N=3,K=4 python sim.py
```

The UVM bench needs Vivado 2026.1 and isn't part of `make` (about 25 seconds, tested with Windows Vivado called from WSL):

```bash
make uvm                                                  # corner test, then random test on seeds 1 to 5
make uvm SEED=7                                           # corner test, then random test on seed 7
make uvm VIVADO_BIN=C:/AMDDesignTools/2026.1/Vivado/bin   # if Vivado is somewhere else
```

Logs go to `sim/uvm/`, one folder per test and seed.

The FPGA build, from a shell with `vivado` on the path (about 45 minutes for all three sizes):

```bash
mkdir build && cd build
vivado -mode batch -source ../scripts/build.tcl                   # all three sizes
vivado -mode batch -source ../scripts/build.tcl -tclargs 4 8 8    # one size: N DW K
```

It writes `build/results.md`, and per size every period tried (`runs.csv`) with its reports.

`PARAMS` sets the RTL parameters (through `dv/sim.py`) and the Python model's sizes (through
`dv/tmac_model.py`) from the same string, so the two can't disagree.
