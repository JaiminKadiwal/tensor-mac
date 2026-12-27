# Interfaces

Every block's ports, widths, and what each signal means in time.

## Conventions

- One clock, `clk_i`. Synchronous, active-high reset `rst_i` that zeroes every register.
  Both are on every block and left out of the tables below.
- **Pulse**: high for exactly one cycle. **Level**: held until changed.
- **Lane buses are packed**: `logic [N-1:0][W-1:0] bus`, lane `i` = `bus[i]` = bits `i*W` to
  `i*W + W-1`. Lanes are raw bits on ports; the MAC reads them as signed (two's complement). See
  decision 010 for why ports are not unpacked arrays.
- `c_o[r][c]` is `[N-1:0][N-1:0][ACC_W-1:0]`: element (r, c) is flat lane `r*N + c`.
- Sizes: `N` (array is N x N), `DW` (operand bits), `K` (products per output). Derived with
  `tmac_pkg`: `ACC_W = acc_w(DW, K)`, `LATENCY = tile_latency(N, K) = 2(N-1) + K`.

## mac

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `a_i`, `b_i` | in | DW, signed | operands, sampled on the edge |
| `clear_i` | in | 1 | level: next edge writes 0. Beats `en_i` |
| `en_i` | in | 1 | level: next edge writes `acc + a*b` |
| `acc_o` | out | ACC_W, signed | registered accumulator |

Priority on each edge: `rst_i`, then `clear_i`, then `en_i`, else hold.

## pe

`mac` ports plus:

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `a_o` | out | DW | `a_i` one cycle later (east neighbour), updates only when `en_i` |
| `b_o` | out | DW | `b_i` one cycle later (south neighbour), updates only when `en_i` |

`clear_i` clears only the accumulator, not the relays.

## systolic_array

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `en_i` | in | 1 | global enable to every PE |
| `clear_i` | in | 1 | global accumulator clear |
| `a_i` | in | N lanes x DW | `a_i[r]` enters row r (west edge) this cycle |
| `b_i` | in | N lanes x DW | `b_i[c]` enters column c (north edge) this cycle |
| `c_o` | out | N x N x ACC_W | `c_o[r][c]` = PE(r,c)'s accumulator |

No handshake inside. The caller must present the skewed wavefront (that's `skew_feeder`'s job).

## ctrl

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `start_i` | in | 1 | taken only when `busy_o` = 0; ignored otherwise |
| `clear_o` | out | 1 | pulse on the cycle start is taken (`en_o` is 0 then) |
| `en_o` | out | 1 | level: high for the LATENCY cycles of FEED + DRAIN |
| `load_o` | out | 1 | level: high for the first K FEED cycles; the source presents step k on the k-th one |
| `done_o` | out | 1 | pulse: `LATENCY + 1` cycles after the start cycle; `c_o` is the finished tile |
| `busy_o` | out | 1 | level: FEED, DRAIN or DONE |

All outputs except `clear_o` depend only on the state (Moore). Cycle table in
[tile_control.md](tile_control.md).

## skew_feeder

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `en_i` | in | 1 | shift the delay lines (same enable as the array) |
| `load_i` | in | 1 | `data_i` is a real step this cycle; when 0 every lane takes 0 |
| `data_i` | in | N lanes x DW | one unskewed step: lane i = element (i, k) |
| `data_o` | out | N lanes x DW | lane i = lane i's input from i enabled cycles ago; lane 0 has no delay |

## tile_engine

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `start_i` | in | 1 | run one tile (see `ctrl`) |
| `busy_o` | out | 1 | a tile is in flight |
| `load_o` | out | 1 | present step k now: k = 0 on the first `load_o` cycle, then 1, 2, ... K-1 |
| `a_col_i` | in | N lanes x DW | `a_col_i[i]` = A[i][k] (column k of A) |
| `b_row_i` | in | N lanes x DW | `b_row_i[j]` = B[k][j] (row k of B) |
| `done_o` | out | 1 | pulse: `c_o` = A x B |
| `c_o` | out | N x N x ACC_W | `c_o[i][j]` = C[i][j], held until the next accepted start |

`load_o` is a Moore output, valid shortly after the clock edge, so a source can read it and drive
the operands in the same cycle.
