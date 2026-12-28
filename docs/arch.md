# Architecture

A parameterized signed-integer systolic-array matrix multiplier. One pass computes one N x N tile
of C = A x B.

## The operation

```
C = A x B         A is N x K, B is K x N, C is N x N (one tile)
C[i][j] = sum over k of A[i][k] * B[k][j]          K multiply-accumulates per output
```

Bigger matrices are computed one N x N tile at a time. PE(i,j) owns C[i][j] and keeps its running
total for the whole tile. Both operands move: rows of A cross west to east, columns of B fall north
to south, and they meet at the PE that needs them.

## Number formats

Inputs are signed DW-bit, range -2^(DW-1) to 2^(DW-1) - 1.

The largest product is (-2^(DW-1)) x (-2^(DW-1)) = 2^(2DW-2), both operands at their most negative.
K of them sum to at most K x 2^(2DW-2). A signed register of width W holds up to 2^(W-1), so

```
2^(ACC_W-1) >= K x 2^(2DW-2)   =>   ACC_W >= 2DW + log2(K)   =>   ACC_W = 2DW + ceil(log2 K)
```

At DW = 8, K = 8: worst product 16,384, worst sum 131,072, ACC_W = 19 (range -262,144 to 262,143).
An 18-bit register tops out at 131,071, one short. When K is not a power of 2 the ceiling leaves
one spare bit (K = 9 needs 19 bits, the formula gives 20). `ACC_W` comes from `tmac_pkg::acc_w`
as a `localparam`, so it can't be set too small by hand.

## Dataflow: output-stationary

Each PE owns one C[i][j] and accumulates it in place over all K steps. Only DW-bit operands move
between PEs; the ACC_W-bit accumulator never leaves its cell. The PE is the verified `mac` plus two
pass-through registers. The MAC stores the product before adding it, two short steps instead of one long one. Weight-stationary would pin one B element per PE and move wide partial
sums instead; it wins when the same weights serve a large batch. See decision 001.

## Geometry and timing

N x N identical PEs, N^2 MACs per cycle at full rate. Every wire between PEs is one cell long at
any N. The cost is skew: if A[i][k] enters row i at cycle i + k and B[k][j] enters column j at
cycle j + k, then after j hops east and i hops south both reach PE(i,j) at cycle **i + j + k**.
The last pair is multiplied in the far corner at cycle 2(N-1) + K - 1 and added one cycle later, so the tile is
settled at

```
LATENCY = 2(N-1) + K + 1      (fill and drain 2(N-1), accumulation depth K, product register 1)
```

## Block diagram

```
            start_i                       a_col_i (A[.][k])      b_row_i (B[k][.])
               |                                |                      |
               v                                v                      v
        +-------------+  load_o, en     +---------------+      +---------------+
        |    ctrl     |---------------->|  skew_feeder  |      |  skew_feeder  |
        | IDLE FEED   |---------------->|      A        |      |      B        |
        | DRAIN DONE  |                 | lane i: 1+i   |      | lane j: 1+j   |
        +-------------+                 +-------+-------+      +-------+-------+
          | clear, en                           | west edge            | north edge
          |                                     v                      v
          |                             +---------------------------------------+
          +---------------------------->|        systolic_array (N x N pe)      |
                                        |  A flows east, B flows south,         |
                                        |  PE(i,j) accumulates C[i][j]          |
                                        +-------------------+-------------------+
                                                            |
                                                            v
                                                     c_o (held until next start)
                       tile_engine = ctrl + 2 x skew_feeder + systolic_array
```

- `ctrl` sequences one tile and drives clear, the global enable and `load_o` ([tile_control.md](tile_control.md)).
- `skew_feeder` turns one unskewed operand step into the diagonal wavefront and pads with zeros.
- `systolic_array` is the compute grid; `pe` = `mac` + relays.

## Stream top level

```
in_*  -->  fifo (K steps)  -->  tile_engine  -- c_o -->  output register  -->  out_*
               | full               ^                         |
               +--> start rule -----+<-- result waiting? -----+
```

`tensor_mac_top` puts one ready/valid stream on each side of `tile_engine`. `tile_engine` can't wait for a
late step, so a tile starts only when all K are buffered. The result moves to an output register, so
the next tile runs while the rows are sent. Rules and timing are in [interfaces.md](interfaces.md#tensor_mac_top),
the reasons in decisions 012 to 015.

Utilization is `K / (2(N-1) + K + 3)` at best: 47% at N = 4, K = 8 and 78% at K = 32. The fill, drain, start
and DONE cycles don't grow with K, so longer tiles use the array better.

## Planned variant: weight-stationary

Same top level, same golden-model regression, other dataflow: `pe_ws` pins one B element in a
weight register, partial sums fall south and drain off the bottom edge, and the controller gains a
weight-load phase. The point is to measure both (cycles per matmul, utilization, `yosys` gate count)
instead of arguing the trade.
