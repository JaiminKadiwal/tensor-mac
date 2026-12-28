# Interfaces

Every block's ports, widths, and what each signal means in time.

## Conventions

- One clock, `clk_i`. Synchronous, active-high reset `rst_i` that zeroes every register
  except FIFO storage, which is read only after it is written.
  Both are on every block and left out of the tables below.
- **Pulse**: high for exactly one cycle. **Level**: held until changed.
- **Lane buses are packed**: `logic [N-1:0][W-1:0] bus`, lane `i` = `bus[i]` = bits `i*W` to
  `i*W + W-1`. Lanes are raw bits on ports; the MAC reads them as signed (two's complement). See
  decision 010 for why ports are not unpacked arrays.
- `c_o[r][c]` is `[N-1:0][N-1:0][ACC_W-1:0]`: element (r, c) is flat lane `r*N + c`.
- Sizes: `N` (array is N x N), `DW` (operand bits), `K` (products per output). Derived with
  `tmac_pkg`: `ACC_W = acc_w(DW, K)`, `LATENCY = tile_latency(N, K) = 2(N-1) + K + 1`.

## mac

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `a_i`, `b_i` | in | DW, signed | operands, sampled on the edge |
| `clear_i` | in | 1 | level: next edge zeroes the accumulator and the product in flight. Beats `en_i` |
| `en_i` | in | 1 | level: next edge stores `a*b` and adds the previous product to `acc` |
| `acc_o` | out | ACC_W, signed | registered accumulator |

Priority on each edge: `rst_i`, then `clear_i`, then `en_i`, else hold. A product shows in `acc_o` after the
second enabled edge, so K products need K + 1 enabled cycles.

The caller sends at most K non-zero products between clears; zero products are free. Past that the sum may not
fit in `ACC_W`.

## pe

`mac` ports plus:

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `a_o` | out | DW | `a_i` one cycle later (east neighbour), updates only when `en_i` |
| `b_o` | out | DW | `b_i` one cycle later (south neighbour), updates only when `en_i` |

`clear_i` clears only the MAC, not the relays.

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
| `clear_o` | out | 1 | pulse on the cycle start is taken (`en_o` is 0 then, `load_o` is 1) |
| `en_o` | out | 1 | level: high for the LATENCY cycles of FEED + DRAIN |
| `load_o` | out | 1 | level: high for K cycles, the start cycle and the first K-1 FEED cycles; the source presents step 0 with the accepted start |
| `done_o` | out | 1 | pulse: `LATENCY + 1` cycles after the start cycle; `c_o` is the finished tile |
| `busy_o` | out | 1 | level: FEED, DRAIN or DONE |

`clear_o` and `load_o` react to `start_i` in the same cycle; the others depend only on the state (Moore). Cycle table in
[tile_control.md](tile_control.md).

## skew_feeder

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `en_i` | in | 1 | shift the delay lines (`en_o` or `load_o`: one cycle ahead of the array) |
| `load_i` | in | 1 | `data_i` is a real step this cycle; when 0 every lane takes 0 |
| `data_i` | in | N lanes x DW | one unskewed step: lane i = element (i, k) |
| `data_o` | out | N lanes x DW | lane i = lane i's input from 1 + i enabled cycles ago |

## tile_engine

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `start_i` | in | 1 | run one tile (see `ctrl`) |
| `busy_o` | out | 1 | a tile is in flight |
| `load_o` | out | 1 | present step k now: k = 0 in the accepted start cycle, then 1, 2, ... K-1 |
| `a_col_i` | in | N lanes x DW | `a_col_i[i]` = A[i][k] (column k of A) |
| `b_row_i` | in | N lanes x DW | `b_row_i[j]` = B[k][j] (row k of B) |
| `done_o` | out | 1 | pulse: `c_o` = A x B |
| `c_o` | out | N x N x ACC_W | `c_o[i][j]` = C[i][j], held until the next accepted start |

`load_o` rises in the same cycle as an accepted `start_i`, so whoever raises `start_i` must have step 0 ready
with it.

## fifo

Parameters `WIDTH`, `DEPTH` (any depth >= 1).

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `in_valid_i`, `in_ready_o`, `in_data_i` | in, out, in | 1, 1, WIDTH | push side; ready = fewer than DEPTH words stored |
| `out_valid_o`, `out_ready_i`, `out_data_o` | out, in, out | 1, 1, WIDTH | pop side; the oldest word is visible while valid |

A full FIFO refuses a push even if it is popped in the same cycle, so `in_ready_o` depends only on
registers.

## tensor_mac_top

A beat is one transfer: a clock edge with `valid` and `ready` both high.

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `in_valid_i` | in | 1 | the source offers a step |
| `in_ready_o` | out | 1 | the operand buffer has room |
| `in_data_i` | in | 2 x N x DW | step k, k = 0 first: low half = column k of A, high half = row k of B, lane 0 lowest |
| `out_valid_o` | out | 1 | a row of C is offered |
| `out_ready_i` | in | 1 | the receiver takes the row |
| `out_data_o` | out | N lanes x ACC_W | `out_data_o[j]` = C[row][j], row 0 first |
| `out_last_o` | out | 1 | with `out_valid_o`: this is row N-1 |

Rules:

1. A tile starts when the buffer is full (exactly K steps), the engine is idle and no finished result is
   waiting in the array. The buffer can't run empty during a tile.
2. The result is copied to the output register in the DONE cycle if that register is empty or its last row
   is taken in that cycle. Otherwise it stays in the array and is copied when the last row leaves.
3. While `out_valid_o` is high and `out_ready_i` is low, the row and `out_last_o` don't change.
4. `in_ready_o` and `out_valid_o` depend only on registers, never on `in_valid_i` or `out_ready_i`.
5. Reset drops everything, including a partly loaded tile. The source must not count a beat offered while
   `rst_i` is high as accepted.

With the receiver stopped, three tiles fit (output register, array, buffer), then `in_ready_o` goes low.

Timing at N = 2, K = 3 with both sides always on. `k0'` is the first step of the second tile, `k0"` of the third:

```
cycle        0    1    2    3    4    5    6    7    8     9     10   11   12
in beat      k0   k1   k2   -    k0'  k1'  k2'  -    -     -     -    -    k0"
buffer full  0    0    0    1    0    0    0    1    1     1     1    1    0
start        0    0    0    1    0    0    0    0    0     0     0    1    0
ctrl state   IDLE IDLE IDLE IDLE FEED FEED FEED FEED DRAIN DRAIN DONE IDLE FEED
load         0    0    0    1    1    1    0    0    0     0     0    1    1
out beat     -    -    -    -    -    -    -    -    -     -     -    row0 row1
out_last_o                                                            0    1
```

First row: `K + 2(N-1) + K + 3` cycles after the first beat (11 here). After that, one tile every
`2(N-1) + K + 3` cycles (8 here).
