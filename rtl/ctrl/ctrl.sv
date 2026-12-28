// ctrl.sv: tile controller. IDLE -> FEED -> DRAIN -> DONE sequences one N x N tile through the
// feeders and the array. Moore outputs, except clear_o and load_o, which react to the accepted start.
module ctrl
    import tmac_pkg::*;
#(
    parameter int N = 2,
    parameter int K = 8
) (
    input  logic clk_i,
    input  logic rst_i,
    input  logic start_i,    // begin a tile; taken only in IDLE
    output logic clear_o,    // zero the accumulators (the cycle start is taken, en_o is 0 then)
    output logic en_o,       // global array + feeder enable
    output logic load_o,     // feeders take a real operand step this cycle (K cycles, from the accepted start)
    output logic done_o,     // one cycle: c_o holds the finished tile
    output logic busy_o      // a tile is in flight (FEED, DRAIN or DONE)
);
    localparam int LATENCY = tile_latency(N, K);   // first FEED cycle .. result settled
    localparam int CNT_W   = cnt_w(LATENCY);
    localparam int LAST_FEED  = N + K - 2;         // last operand enters the array
    localparam int LAST_DRAIN = LATENCY - 1;       // corner PE adds its last product

    ctrl_state_t state, next_state;
    logic [CNT_W-1:0] cnt;                         // cycles since leaving IDLE; first FEED = 0

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state <= CTRL_IDLE;
            cnt   <= '0;
        end else begin
            state <= next_state;
            if (state == CTRL_IDLE) cnt <= '0;
            else                    cnt <= cnt + 1'b1;
        end
    end

    always_comb begin
        next_state = state;
        clear_o    = 1'b0;
        en_o       = 1'b0;
        load_o     = 1'b0;
        done_o     = 1'b0;
        busy_o     = 1'b1;

        case (state)
            CTRL_IDLE: begin
                busy_o = 1'b0;
                // Clear on the accepted start, not for all of IDLE: the finished tile stays
                // readable in c_o until the next start. en_o is 0 here, so clear never
                // collides with an accumulate (clear has priority over enable in mac.sv).
                if (start_i) begin
                    clear_o    = 1'b1;
                    load_o     = 1'b1;             // step 0 goes into the feeders' edge registers
                    next_state = CTRL_FEED;
                end
            end
            CTRL_FEED: begin
                en_o   = 1'b1;
                load_o = ((cnt + 1'b1) < CNT_W'(K));   // steps 1 .. K-1
                if (cnt == CNT_W'(LAST_FEED)) next_state = CTRL_DRAIN;
            end
            CTRL_DRAIN: begin
                en_o = 1'b1;
                if (cnt == CNT_W'(LAST_DRAIN)) next_state = CTRL_DONE;
            end
            CTRL_DONE: begin
                done_o     = 1'b1;
                next_state = CTRL_IDLE;
            end
            default: next_state = CTRL_IDLE;
        endcase
    end
endmodule
