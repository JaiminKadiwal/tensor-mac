# Requirements

Each requirement names the test that checks it. Results are in [verification.md](verification.md).

| ID | Requirement | Checked by |
|---|---|---|
| R1 | `tile_engine` computes C = A x B exactly for signed DW-bit A (N x K) and B (K x N), for any N >= 1, K >= 1 | `test_tile_engine` at N/DW/K = 2/8/8, 1/8/3, 3/8/4, 4/16/4 |
| R2 | The accumulator never overflows: `ACC_W = 2*DW + ceil(log2 K)` holds K worst-case products (assumes at most K non-zero products per clear, which R7 checks in simulation) | formal proof `formal/mac.sby` (k-induction) |
| R3 | `done_o` is high exactly `2 + 2(N-1) + K` cycles after the cycle `start_i` is taken, for one cycle | `test_ctrl`, `test_tile_engine` |
| R4 | `c_o` holds the finished tile from `done_o` until the next accepted start | `test_tile_engine` (checked every idle cycle) |
| R5 | `start_i` is ignored while a tile is in flight (`busy_o` = 1) | `test_ctrl`, `test_tile_engine` (random start pulses while busy) |
| R6 | Tiles run back to back with no reset between them | `test_tile_engine` (one reset per 300 tiles) |
| R7 | `load_o` is high for exactly K cycles per tile, starting with the accepted start; operand ports are ignored when it is low | `test_tile_engine` (random junk on the ports when `load_o` = 0) |
| R8 | Synchronous active-high `rst_i` returns every block to idle with zeroed registers (FIFO storage excepted), from any state | `test_ctrl`, `test_skew_feeder`, `test_fifo`, `test_tensor_mac_top` (random resets mid-traffic) |
| R9 | N, DW, K are per-instance parameters; widths derived from them can't be set by hand | `tmac_pkg` functions as `localparam`s; regressions at 4 sizes |
| R10 | `tensor_mac_top` returns every tile exactly once, in order, for any valid/ready pattern on both sides | `test_tensor_mac_top` (random rates from 5% to 100%, 6 sizes) |
| R11 | A stalled output beat doesn't change; `in_ready_o` and `out_valid_o` don't depend on `in_valid_i` or `out_ready_i` in the same cycle | `test_tensor_mac_top` (checked every cycle) |
| R12 | With both sides always on, a tile takes `2(N-1) + K + 3` cycles, so utilization is `K / (2(N-1) + K + 3)` | `test_tensor_mac_top` (exact cycle checks) |
| R13 | With the receiver stopped, exactly 3K beats are accepted and none is lost | `test_tensor_mac_top` |

## Out of scope for now

- Matrices bigger than N x N: tiled by the caller, one N x N tile per `start_i`.
- Weight-stationary dataflow: stretch goal, see [arch.md](arch.md#planned-variant-weight-stationary).
- Running on the board. The FPGA build is out of context, see [verification.md](verification.md#fpga-build).
