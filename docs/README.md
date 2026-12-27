# docs

| File | Holds |
|---|---|
| [spec.md](spec.md) | numbered, testable requirements and what is out of scope |
| [arch.md](arch.md) | the operation, number formats, dataflow, geometry, block diagram, latency math |
| [interfaces.md](interfaces.md) | every block's ports, widths, and when each signal is valid |
| [tile_control.md](tile_control.md) | controller FSM, skew feeder, cycle contract, why tiles can run back to back |
| [verification.md](verification.md) | how each block is checked, results, mutation tests, how to reproduce |
| [decisions.md](decisions.md) | the design choices and why, numbered, newest at the bottom |
| [status.md](status.md) | what is done and what is next |

If a block and [interfaces.md](interfaces.md) disagree, interfaces.md wins and the block is the bug.
