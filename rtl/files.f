# RTL compile order, one path per line, relative to the repo root.
# Packages first: every module that imports them must come after.
rtl/pkg/tmac_pkg.sv
rtl/core/mac.sv
rtl/core/pe.sv
rtl/core/systolic_array.sv
rtl/ctrl/ctrl.sv
rtl/ctrl/skew_feeder.sv
rtl/common/fifo.sv
rtl/top/tile_engine.sv
rtl/top/tensor_mac_top.sv
