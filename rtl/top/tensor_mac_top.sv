// tensor_mac_top.sv: ready/valid streams around tile_engine.
// In: one operand step per beat, k = 0 .. K-1 (low half = column k of A, high half = row k of B).
// Out: one row of C per beat, row 0 first, out_last_o on row N-1.
// A tile starts only when all K of its steps are buffered, because tile_engine cannot wait for one.
// A finished tile is copied to the output register, so the next tile can run while it is sent.
module tensor_mac_top
    import tmac_pkg::*;
#(
    parameter  int N  = 2,
    parameter  int DW = 8,
    parameter  int K  = 8,
    localparam int ACC_W = acc_w(DW, K)
) (
    input  logic                    clk_i,
    input  logic                    rst_i,
    input  logic                    in_valid_i,
    output logic                    in_ready_o,
    input  logic [2*N*DW-1:0]       in_data_i,     // {row k of B, column k of A}, lane 0 lowest
    output logic                    out_valid_o,
    input  logic                    out_ready_i,
    output logic [N-1:0][ACC_W-1:0] out_data_o,    // out_data_o[j] = C[row][j], signed
    output logic                    out_last_o     // this is row N-1
);
    localparam int ROW_W = cnt_w(N - 1);

    logic start, busy, load, done;
    logic [2*N*DW-1:0] step;
    logic [N-1:0][N-1:0][ACC_W-1:0] c;             // result, held in the array until the next start

    // Operand buffer, exactly one tile deep: full means all K steps are here.
    logic unused_fifo_valid;                       // never empty while load is high, see start
    fifo #(.WIDTH(2*N*DW), .DEPTH(K)) u_fifo (
        .clk_i(clk_i), .rst_i(rst_i),
        .in_valid_i(in_valid_i), .in_ready_o(in_ready_o), .in_data_i(in_data_i),
        .out_valid_o(unused_fifo_valid), .out_ready_i(load), .out_data_o(step)
    );

    tile_engine #(.N(N), .DW(DW), .K(K)) u_engine (
        .clk_i(clk_i), .rst_i(rst_i), .start_i(start), .busy_o(busy), .load_o(load),
        .a_col_i(step[N*DW-1:0]), .b_row_i(step[2*N*DW-1:N*DW]), .done_o(done), .c_o(c)
    );

    // Output register: rows shift down, so row 0 of out_c is always the one on the port.
    logic [N-1:0][N-1:0][ACC_W-1:0] out_c;
    logic [ROW_W-1:0] out_row;
    logic c_waiting;                               // a finished tile is still in the array
    logic out_fire, out_free, copy;

    assign out_data_o = out_c[0];
    assign out_last_o = (out_row == ROW_W'(N - 1));
    assign out_fire   = out_valid_o && out_ready_i;
    assign out_free   = !out_valid_o || (out_fire && out_last_o);
    assign copy       = (done || c_waiting) && out_free;

    // A start clears the accumulators, so it must not happen while a result still waits there.
    assign start = !in_ready_o && !busy && !c_waiting;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            out_c       <= '0;
            out_row     <= '0;
            out_valid_o <= 1'b0;
            c_waiting   <= 1'b0;
        end else begin
            c_waiting <= (done || c_waiting) && !copy;
            if (copy) begin
                out_c       <= c;
                out_row     <= '0;
                out_valid_o <= 1'b1;
            end else if (out_fire) begin
                out_c <= out_c >> (N*ACC_W);
                if (out_last_o) out_valid_o <= 1'b0;
                else            out_row     <= out_row + 1'b1;
            end
        end
    end
endmodule
