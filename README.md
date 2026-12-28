# tensor-mac

[![CI](https://github.com/JaiminKadiwal/tensor-mac/actions/workflows/ci.yml/badge.svg)](https://github.com/JaiminKadiwal/tensor-mac/actions/workflows/ci.yml)

A parameterized **signed-integer systolic-array matrix-multiply engine** in SystemVerilog, verified three ways:
constrained-random cocotb regression against NumPy, an unbounded formal proof with SymbiYosys, and mutation
testing to show the tests catch real bugs. The MAC also has a UVM bench. One `make`, open-source tools only, reproduces
every check count and proof below except the UVM row; that row and the FPGA numbers need Vivado and don't run in CI.

## Results

| Block | What it is | Verification | Result |
|---|---|---|---|
| `mac` | signed DW x DW multiply, product register, ACC_W accumulator, sync clear and enable | SV testbench (signed corners, accumulate over K, clear while enabled) | 18 / 18 checks |
| | | cocotb, constrained random vs an independent Python model | 10,000 checks, 0 mismatches |
| | | formal (SymbiYosys + z3): accumulator can't overflow with up to K non-zero products per clear | proven for all time (k-induction) |
| | | UVM (Vivado xsim, run locally): random and corner tests, reference-model scoreboard, functional coverage | 100,384 checks over 6 runs, 57 of 57 coverage bins |
| `pe` | output-stationary processing element: one MAC + registered A and B relay | cocotb vs a two-chain reference model | 10,000 checks, 0 mismatches |
| `systolic_array` | N x N grid of PEs, A flows east, B flows south | cocotb vs NumPy `A @ B`, 500 random tiles | 2,000 checks at N=2, 4,500 at N=3, 0 mismatches |
| `ctrl` | tile FSM: IDLE, FEED, DRAIN, DONE | cocotb vs a cycle-contract model, random starts and resets | 25,000 checks at each of 3 sizes |
| `skew_feeder` | edge register per lane, lane i skewed i cycles, zero padding | cocotb vs per-lane delay models | 10,000 at N=2, 20,000 at N=4 DW=16 |
| `tile_engine` | controller + 2 feeders + array: one start, K steps in, C out | cocotb vs NumPy, 300 back-to-back tiles after one reset | 4 sizes up to N=4 DW=16, 26,105 checks, 0 mismatches |
| `fifo` | operand buffer, any depth | cocotb vs a Python deque; formal proof that every word leaves intact and in order | 112,703 checks at 3 depths, 0 mismatches; proven at the same 3 depths |
| `tensor_mac_top` | ready/valid streams around the engine: one step per beat in, one row of C per beat out | cocotb vs NumPy, random backpressure on both sides, stopped receiver, resets mid-tile, full-scale results | 6 sizes, 230,397 checks, 0 mismatches; 47% utilization at N=4 K=8, the best this schedule allows |

**Do the tests have teeth?** 33 deliberately broken designs were each caught: 18 in the stream top level and its
FIFO, five broken controllers, three around the operand feeders, six broken MACs (among them `signed` removed and
the product register bypassed), and a one-bit-narrower accumulator, which makes the formal proof fail with the exact
worst-case trace: eight back-to-back (-128) x (-128) products. Full list in [docs/verification.md](docs/verification.md).
The UVM bench catches nine broken MACs, including that narrow accumulator, which its random test alone misses.

### On an FPGA

Post-route results for `tensor_mac_top` on `xc7a35tcpg236-1` (Artix-7, speed grade -1), Vivado 2026.1. Fmax is the
tightest clock constraint that met timing after route.

| N / DW / K | Fmax | LUT | FF | DSP | BRAM |
|---|---|---|---|---|---|
| 2/8/8 | 312.5 MHz | 155 | 159 | 4 | 0 |
| 4/8/8 | 277.8 MHz | 440 | 596 | 16 | 0 |
| 4/16/4 | 243.9 MHz | 555 | 1105 | 16 | 0 |

Built out of context: register-to-register paths only, I/O paths not timed, not run on a board. The first
version reached 120.5 MHz at 4/8/8; registering the operands and the product raised the clock 2.3 times for one
extra cycle per tile ([decision 016](docs/decisions.md)).
Details in [docs/verification.md](docs/verification.md#fpga-build).

## One tile in the waveform

![2x2 tile, K = 8: skewed inputs, accumulators settle at cycle 2(N-1)+K+1](docs/waveform_tile.png)

Row 1 of A and column 1 of B enter one cycle late, so each PE(i,j) starts at cycle i+j. Each product is
stored for one cycle before it is added, so PE(0,0) finishes at cycle 9; the far corner PE(1,1) finishes last, at
cycle 2(N-1)+K+1 = 11.

## Design

```
   start_i      A columns          B rows
      |             |                  |
   [ctrl] ----> [skew_feeder]     [skew_feeder]      lane i: 1 + i registers, zero padded
      |             | (skewed)         | (skewed)
      |             v                  v
      |   A --> [PE 0,0] --> [PE 0,1] -->
      +-->           |          |
          A --> [PE 1,0] --> [PE 1,1] -->
                     |          |
                     v          v
 each PE: prod <= a*b, acc <= acc + prod, and passes a east and b south one cycle later
```

- **Operation:** C = A x B, one N x N tile of C per pass, K multiply-accumulates per output.
- **Dataflow: output-stationary.** Each PE keeps its own C[i][j]; only 8-bit operands move between PEs, the wide
  accumulator never leaves its cell. Weight-stationary is the planned comparison (see roadmap).
- **Accumulator width from the worst case, not a guess:** the largest signed product is 2^(2DW-2), K of them need
  `ACC_W = 2*DW + clog2(K)` bits (19 bits at DW=8, K=8). It is a `localparam` so it cannot be set too small.
- **Latency:** PE(i,j) starts at cycle i+j; the tile is done at 2(N-1)+K+1 (wavefront fill, accumulation depth,
  product register).
- **No ready/valid inside the array:** it is statically scheduled on one global enable, so no cell can stall on its
  own. Flow control belongs at the array edge.
- **Tiles back to back, no reset:** the feeders pad zeros through the drain, so every register that feeds a PE is 0
  when the tile finishes. The result holds in `c_o` until the next start.

Design docs: [requirements](docs/spec.md), [architecture](docs/arch.md), [interfaces](docs/interfaces.md),
[tile control](docs/tile_control.md), [verification](docs/verification.md), [decisions](docs/decisions.md).

## Bugs found along the way

- **N drivers on one net, lint still clean.** The B-edge `assign` sat inside the row loop, so every row drove the
  same wire. Verilator stayed quiet because the drivers agreed. Fixed with its own column-only loop.
- **A latency that only worked at N=2.** A hand-counted `+1` drain matched 2(N-1)+K only when N=2. Re-running at
  N=3 exposed it; the test now uses the formula.
- **True but not inductive.** "Shadow accumulator equals the real one" passed the base case but failed induction on an
  unreachable state. Adding a magnitude-vs-depth invariant made the proof close.
- **`-2**14` is `(-2)**14`.** Unary minus binds tighter than `**`, which turned the formal lower bound positive.
- **A result that vanished one cycle after DONE.** The first controller cleared the accumulators for all of IDLE.
  Clearing only on the accepted start keeps the result and still never collides with an accumulate.
- **Ports that compiled but never connected.** Icarus accepted unpacked-array ports between two modules and left them
  X. The array had passed alone because cocotb drove its ports directly. Lane buses are packed now.
- **20,007 checks that tested almost nothing.** The first random UVM run passed, but functional coverage was 33%. With
  the K-product limit written as a constraint, xsim ignored the `dist` weights and made nearly every clock a reset. The
  sequence now applies the limit after `randomize()`.
- **An FSM that only broke at N=1.** With one PE there was no drain cycle; the controller visited DRAIN anyway and
  missed its exit. The controller test runs at N=1 now.

## Quick start

Tools: Icarus Verilog, Verilator, Yosys, SymbiYosys, z3 (all in the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build)),
plus Python 3 with the pinned packages.

```bash
git clone https://github.com/JaiminKadiwal/tensor-mac.git && cd tensor-mac
pip install -r requirements.txt
make            # lint + SV testbench + 22 cocotb runs + formal proofs of the MAC and FIFO
```

Single steps: `make lint`, `make sim`, `make cocotb`, `make formal`, `make clean`.
`make uvm` runs the UVM bench and needs Vivado's simulator ([how to run](docs/verification.md#how-to-run)).
Tested on Ubuntu with Icarus 12.0, Verilator 5.032, Yosys 0.52, SymbiYosys 0.66, z3 4.13, Python 3.13, cocotb 2.0.1.

## Layout

```
rtl/      files.f                           compile order (packages first), used by make, cocotb, formal
  pkg/    tmac_pkg.sv                       width formulas and the controller state type
  core/   mac.sv  pe.sv  systolic_array.sv  the compute grid
  ctrl/   ctrl.sv  skew_feeder.sv           tile FSM and operand skew
  common/ fifo.sv                           ready/valid FIFO
  top/    tile_engine.sv                    ctrl + feeders + array
          tensor_mac_top.sv                 ready/valid streams around tile_engine
tb/       mac_tb.sv                         SystemVerilog self-checking testbench
dv/       test_*.py  sim.py  tmac_model.py  cocotb regressions, runner, shared model helpers
  uvm/    mac_*.sv  mac_*.svh  run.py       UVM bench for the MAC and its runner
formal/   mac.sby  fifo.sby                 SymbiYosys proof jobs
scripts/  build.tcl                         Vivado place and route, Fmax search
docs/     spec, arch, interfaces, tile_control, verification, decisions, status
```

## Roadmap

- [x] MAC, processing element, N x N array, each verified (above)
- [x] Control FSM and operand feeders, integrated as `tile_engine` and verified at 4 sizes
- [x] Top level with ready/valid streams, verified under random backpressure at 6 sizes, utilization measured
- [x] FPGA place and route on Artix-7 (xc7a35t) in Vivado, out of context: LUT, DSP, Fmax and worst path at 3 sizes
- [x] UVM bench for the MAC with functional coverage (local runs, Vivado xsim)
- [ ] Formal checks on the controller
- [ ] Weight-stationary variant, measured against output-stationary on the same tests

## License

MIT
