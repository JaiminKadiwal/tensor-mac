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
| FIFO | `rtl/common/fifo.sv` | Done, verified at 3 depths (cocotb, formal) |
| Stream top level | `rtl/top/tensor_mac_top.sv` | Done, verified at 6 sizes |
| Formal on control | | M16: e.g. `load_o` high exactly K cycles per tile, `done_o` never while `en_o` |
| FPGA build | `scripts/build.tcl` | Done at 3 sizes, out of context: 120.5 MHz at N=4 DW=8 K=8, [results](verification.md#fpga-build) |

## Open

- M15 design walkthrough of `tensor_mac_top`: parked 2026-12-27, to do before the project is called finished.
- Fmax fix, to be chosen: the FIFO read, the multiply and the add share one cycle in PE(0,0). Option 1 registers the
  operands after the `load_o` gate; option 2 also registers the product and puts the MAC in a DSP. The RTL is unchanged.
