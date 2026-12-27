// fifo.sv: synchronous FIFO, circular buffer with read/write pointers and an occupancy count.
// Any DEPTH >= 1. A full FIFO refuses a push even if it is popped in the same cycle, so in_ready_o
// depends only on registers.
module fifo #(
    parameter int WIDTH = 8,
    parameter int DEPTH = 10
) (
    input logic clk_i, rst_i, in_valid_i, out_ready_i,
    input logic [WIDTH - 1 : 0] in_data_i,
    output logic in_ready_o, out_valid_o,
    output logic [WIDTH - 1 : 0] out_data_o
);
    localparam int IDX_W = (DEPTH <= 1) ? 1 : $clog2(DEPTH);
    logic [WIDTH-1:0] mem [DEPTH-1:0];           // not reset: a word is read only after it is written
    logic [IDX_W-1:0] wr_ptr, rd_ptr;
    logic [IDX_W:0] count;                       // words currently stored
    logic push, pop;

    assign in_ready_o  = count<(IDX_W+1)'(DEPTH);
    assign out_valid_o = count > 0;
    assign out_data_o  = mem[rd_ptr];
    assign push = in_valid_i && in_ready_o;
    assign pop  = out_valid_o && out_ready_i;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            wr_ptr <= '0;
            rd_ptr <= '0;
            count <= '0;
        end else begin
            if (push) begin
                mem[wr_ptr] <= in_data_i;
                wr_ptr <= (wr_ptr == IDX_W'(DEPTH-1)) ? '0 : wr_ptr + 1'b1;
            end
            if (pop) rd_ptr <= (rd_ptr == IDX_W'(DEPTH-1)) ? '0 : rd_ptr + 1'b1;
            count <= count + (IDX_W+1)'(push) - (IDX_W+1)'(pop);
        end
    end

    `ifdef FORMAL
    // Follow one arbitrary word: it must leave intact, after exactly the words that were ahead of it.
    // The solver picks which push to follow, so this holds for every word: no loss, no reordering.
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk_i) f_past_valid <= 1'b1;
    initial assume (rst_i);

    (* anyseq *) logic f_pick;
    logic f_have, f_was_full;
    logic [WIDTH-1:0] f_word;
    logic [IDX_W-1:0] f_slot;                    // where the followed word is stored
    logic [IDX_W:0]   f_ahead;                   // words that must leave before it

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            f_have     <= 1'b0;
            f_was_full <= 1'b0;
        end else begin
            if (count == DEPTH) f_was_full <= 1'b1;
            if (!f_have && push && f_pick) begin
                f_have  <= 1'b1;
                f_word  <= in_data_i;
                f_slot  <= wr_ptr;
                f_ahead <= count - pop;
            end else if (f_have && pop) begin
                if (f_ahead == 0) f_have  <= 1'b0;
                else              f_ahead <= f_ahead - 1'b1;
            end
        end

        if (f_past_valid) begin
            assert (count <= DEPTH);
            assert (wr_ptr < DEPTH && rd_ptr < DEPTH);
            assert (wr_ptr == (rd_ptr + count) % DEPTH);
            if (f_have) begin
                assert (f_ahead < count);
                assert (f_slot == (rd_ptr + f_ahead) % DEPTH);
                assert (mem[f_slot] == f_word);
                if (f_ahead == 0) assert (out_valid_o && out_data_o == f_word);
            end
            cover (count == DEPTH);
            cover (f_was_full && count == 0);
            cover (f_was_full && f_have && f_ahead == 0 && pop);
        end
    end
    `endif
endmodule
