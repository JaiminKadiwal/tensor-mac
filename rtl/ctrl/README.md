# rtl/ctrl

`ctrl`: the tile FSM (IDLE, FEED, DRAIN, DONE). `skew_feeder`: an edge register per lane plus i cycles of
skew for lane i, padded with zeros. Cycle contract in `docs/tile_control.md`.
