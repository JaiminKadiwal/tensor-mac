# Tile control: ctrl + skew_feeder

The array runs in lockstep on one enable, with no handshake inside, because the skew makes every
operand's arrival time known at design time. Two blocks turn "here are K operand steps" into a
correctly timed tile: `skew_feeder` builds the diagonal wavefront and `ctrl` decides when things
happen.

## The feeder: a delay line per lane

The array needs A[i][k] at row i's edge on cycle **i + k** (see [arch.md](arch.md#geometry-and-timing)).
The source supplies step k (one column of A, one row of B) on FEED cycle k. So lane i only needs a
delay of exactly i cycles: i registers in a row, lane 0 straight through.

```
step k arrives at cycle k  -->  lane 0: 0 registers --> edge at k
                               lane 1: 1 register  --> edge at k + 1
                               lane 2: 2 registers --> edge at k + 2
```

When `load_i` is low a lane takes 0, the additive identity: a PE that multiplies a 0 adds nothing.
Registers: N(N-1)/2 per feeder, times DW bits (N = 4, DW = 16: 6 x 16 = 96 flip-flops per operand).

## The controller

```
            start_i (clear_o)       cnt = N+K-2             cnt = 2(N-1)+K-1
   IDLE --------------------> FEED ---------------> DRAIN ------------------> DONE
    ^      en=0              en=1                  en=1                      en=0
    |                        load=1 while cnt<K    load=0                    done=1
    |                                                                          |
    +--------------------------------------------------------------------------+
            (N = 1: FEED goes straight to DONE, there is no drain)
```

`cnt` counts cycles since leaving IDLE; the first FEED cycle is `cnt = 0`.

| Phase | cnt | `en_o` | `load_o` | `done_o` | What happens |
|---|---|---|---|---|---|
| IDLE + start | (start cycle) | 0 | 0 | 0 | `clear_o` = 1: accumulators zeroed on this edge |
| FEED | 0 to K-1 | 1 | 1 | 0 | real steps enter the feeders |
| FEED | K to N+K-2 | 1 | 0 | 0 | feeders take zeros; delayed lanes still emit real operands |
| DRAIN | N+K-1 to 2(N-1)+K-1 | 1 | 0 | 0 | last operands travel to the far corner (N-1 cycles) |
| DONE | 2(N-1)+K | 0 | 0 | 1 | `c_o` = A x B |
| IDLE | | 0 | 0 | 0 | `c_o` held |

FEED ends at N+K-2 because the last real operand (lane N-1, step K-1) reaches the edge at
(N-1) + (K-1). DRAIN is N-1 cycles: (2(N-1)+K-1) - (N+K-1) + 1 = N-1.

### Worked timeline: N = 2, K = 2 (LATENCY = 4)

| cycle | phase | load | west edge row 0 | west edge row 1 | note |
|---|---|---|---|---|---|
| s | IDLE | 0 | | | start taken, `clear_o` = 1 |
| 0 | FEED | 1 | A[0][0] | 0 | PE(0,0) does its 1st MAC |
| 1 | FEED | 1 | A[0][1] | A[1][0] | |
| 2 | FEED | 0 | 0 | A[1][1] | last real operand enters |
| 3 | DRAIN | 0 | 0 | 0 | PE(1,1) does its last MAC (1 + 1 + 1) |
| 4 | DONE | 0 | 0 | 0 | `done_o` = 1, C settled |

## Clear on start, hold until the next start

`mac` gives clear priority over accumulate, so clearing during FEED cycle 0 would throw away
PE(0,0)'s first product. Clearing for all of IDLE avoids that but wipes the result one cycle after
DONE. So `clear_o` fires only on the cycle `start_i` is taken. `en_o` is 0 then, nothing collides,
and `c_o` stays readable from DONE until the next start (decision 005).

## Why tiles can run back to back without a reset

The relays inside the array keep the last operands they saw, so a new tile could add the previous
tile's leftovers. The zero padding prevents that. At DONE (cnt = 2(N-1)+K):

- **Feeder**: lane i has taken zeros since cnt = K, that's 2(N-1) >= i shifts, so all its
  registers hold 0.
- **Array links**: the link into column c holds what entered the row edge at cnt = LATENCY - c.
  For c <= N-1 that is >= N + K - 1, later than row i's last real operand at K - 1 + i (i <= N-1).
  So every link that feeds a PE holds 0.

The only non-zero values left are in the relays off the far east and south edges, which feed
nothing. So the next tile starts from clean pipes with just the accumulator clear. The test runs 300
tiles per configuration after a single reset (decision 008).
