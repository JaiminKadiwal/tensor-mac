// tmac_pkg.sv: shared types and width formulas. Names only, no signals and no logic.
// Sizes (N, DW, K) stay module parameters so each instance can be elaborated at its own size;
// this package holds the formulas that turn those parameters into widths.
package tmac_pkg;

    // Functions assign to their own name instead of using return: Yosys 0.52 rejects return here.
    // Accumulator width from the worst case: K products of (-2^(DW-1)) x (-2^(DW-1)) = K * 2^(2DW-2)
    // must fit a signed register, so ACC_W >= 2*DW + log2(K). K <= 1 keeps one spare bit.
    function automatic int acc_w(input int dw, input int k);
        acc_w = 2*dw + ((k <= 1) ? 1 : $clog2(k));
    endfunction

    // Cycles from the first FEED cycle until the last PE's result is settled: wavefront fill
    // and drain across the array, 2(N-1), plus the accumulation depth, K, plus 1 for the MAC's
    // product register.
    function automatic int tile_latency(input int n, input int k);
        tile_latency = 2*(n-1) + k + 1;
    endfunction

    // Width of a counter that must hold 0 .. max_val.
    function automatic int cnt_w(input int max_val);
        cnt_w = (max_val <= 1) ? 1 : $clog2(max_val + 1);
    endfunction

    // Tile controller phases.
    typedef enum logic [1:0] {
        CTRL_IDLE,   // waiting for start_i; accumulators and results held
        CTRL_FEED,   // operands are entering the array (K real steps, then zero padding)
        CTRL_DRAIN,  // feeders idle (zeros), last operands travel to the far corner and are added
        CTRL_DONE    // one cycle: c_o is the finished tile
    } ctrl_state_t;

endpackage
