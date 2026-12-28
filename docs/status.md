# Status

| Block | File | Status |
|---|---|---|
| Package | `rtl/pkg/tmac_pkg.sv` | Done: `acc_w`, `tile_latency`, `cnt_w`, `ctrl_state_t` |
| MAC | `rtl/core/mac.sv` | Done, verified (TB, cocotb, formal, UVM) |
| PE | `rtl/core/pe.sv` | Done, verified |
| Array | `rtl/core/systolic_array.sv` | Done, verified at 2 sizes |
| Controller | `rtl/ctrl/ctrl.sv` | Done, verified at 3 sizes |
| Feeder | `rtl/ctrl/skew_feeder.sv` | Done, verified at 2 sizes |
| Tile engine | `rtl/top/tile_engine.sv` | Done, verified at 4 sizes |
| FIFO | `rtl/common/fifo.sv` | Done, verified at 3 depths (cocotb, formal) |
| Stream top level | `rtl/top/tensor_mac_top.sv` | Done, verified at 6 sizes |
| UVM bench for the MAC | `dv/uvm/` | Done: 2 tests, 57 of 57 bins, [results](verification.md#uvm-bench-for-the-mac). Local only, CI has no Vivado |
| Formal on control | | M16: e.g. `load_o` high exactly K cycles per tile, `done_o` never while `en_o` |
| FPGA build | `scripts/build.tcl` | Done at 3 sizes, out of context: 277.8 MHz at N=4 DW=8 K=8, [results](verification.md#fpga-build) |

## Open

- M15 design walkthrough of `tensor_mac_top`: parked 2026-12-27, to do before the project is called finished.
- Design walkthrough of the MAC's UVM bench: parked 2026-12-28, to do together with the M15 one.
- Board run: needs a wrapper that makes the clock from the 12 MHz input, feeds tiles from on-chip memory and checks
  the results. Not designed yet.
