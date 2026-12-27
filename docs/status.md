# Status

| Block | File | Status |
|---|---|---|
| Package | `rtl/pkg/tmac_pkg.sv` | Done: `acc_w`, `tile_latency`, `cnt_w`, `ctrl_state_t` |
| MAC | `rtl/core/mac.sv` | Done, verified (TB, cocotb, formal) |
| PE | `rtl/core/pe.sv` | Done, verified |
| Array | `rtl/core/systolic_array.sv` | Done, verified at 2 sizes |
| Controller | `rtl/ctrl/ctrl.sv` | Done, verified at 3 sizes |
| Feeder | `rtl/ctrl/skew_feeder.sv` | Done, verified at 2 sizes |
| Tile engine | `rtl/top/tile_engine.sv` | Done, verified at 4 sizes |
| Stream top level | `rtl/top/tensor_mac_top.sv` | Next (M15): ready/valid streams, backpressure, utilization |
| Formal on control | | M16: e.g. `load_o` high exactly K cycles per tile, `done_o` never while `en_o` |
| FPGA build | | M16: Vivado on `xc7a35tcpg236-1`, LUT/DSP/Fmax |
