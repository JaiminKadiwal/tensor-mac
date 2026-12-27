# rtl/top

`tile_engine`: `ctrl` + two `skew_feeder`s + `systolic_array`. One `start_i`, K operand steps on
`load_o`, one `done_o`, result held in `c_o`. `tensor_mac_top`: `fifo` + `tile_engine` + output
register, with ready/valid streams on both sides. Contract in `docs/interfaces.md`.
