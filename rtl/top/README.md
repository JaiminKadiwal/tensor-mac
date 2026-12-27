# rtl/top

`tile_engine`: `ctrl` + two `skew_feeder`s + `systolic_array`. One `start_i`, K operand steps on
`load_o`, one `done_o`, result held in `c_o`. The stream wrapper `tensor_mac_top` (M15) goes here.
