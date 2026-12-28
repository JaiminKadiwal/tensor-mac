# rtl/pkg

Shared names only: width formulas and types, no signals and no logic. Sizes stay module
parameters; this package turns them into widths. Compiled first (see `../files.f`).

| Name | What |
|---|---|
| `acc_w(dw, k)` | accumulator width, `2*dw + ceil(log2 k)` |
| `tile_latency(n, k)` | first FEED cycle to settled result, `2(n-1) + k + 1` |
| `cnt_w(max)` | counter width that holds 0 .. max |
| `ctrl_state_t` | `CTRL_IDLE`, `CTRL_FEED`, `CTRL_DRAIN`, `CTRL_DONE` |
