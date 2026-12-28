# rtl/core

The compute grid. `mac` (signed multiply, product register, accumulator, sync clear and enable) -> `pe` (`mac` +
registered A and B relays) -> `systolic_array` (N x N `pe`, A east, B south). No control here: the
array only does what `en_i` and `clear_i` say.
