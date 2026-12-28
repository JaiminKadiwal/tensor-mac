// tile_engine.sv: controller + A and B skew feeders + N x N output-stationary array.
// start_i runs one tile: while load_o is high the source presents one operand step per cycle,
// k = 0 .. K-1 in order (a_col_i = column k of A, b_row_i = row k of B). load_o rises in the same cycle
// as the accepted start_i, so step 0 must be ready with it. done_o is high for one
// cycle when c_o = A x B; c_o then holds until the next start.
module tile_engine
    import tmac_pkg::*;
#(
    parameter  int N  = 2,
    parameter  int DW = 8,
    parameter  int K  = 8,
    localparam int ACC_W = acc_w(DW, K)
) (
    input  logic                    clk_i,
    input  logic                    rst_i,
    input  logic                    start_i,
    output logic                    busy_o,
    output logic                    load_o,
    input  logic [N-1:0][DW-1:0]           a_col_i,   // a_col_i[i] = A[i][k], signed
    input  logic [N-1:0][DW-1:0]           b_row_i,   // b_row_i[j] = B[k][j], signed
    output logic                           done_o,
    output logic [N-1:0][N-1:0][ACC_W-1:0] c_o        // c_o[i][j] = C[i][j], signed
);
    logic clear, en, feed_en;
    logic [N-1:0][DW-1:0] a_edge, b_edge;

    ctrl #(.N(N), .K(K)) u_ctrl (
        .clk_i(clk_i), .rst_i(rst_i), .start_i(start_i),
        .clear_o(clear), .en_o(en), .load_o(load_o), .done_o(done_o), .busy_o(busy_o)
    );

    assign feed_en = en || load_o;                    // step 0 is taken before the array is enabled

    skew_feeder #(.N(N), .DW(DW)) u_feed_a (
        .clk_i(clk_i), .rst_i(rst_i), .en_i(feed_en), .load_i(load_o),
        .data_i(a_col_i), .data_o(a_edge)
    );

    skew_feeder #(.N(N), .DW(DW)) u_feed_b (
        .clk_i(clk_i), .rst_i(rst_i), .en_i(feed_en), .load_i(load_o),
        .data_i(b_row_i), .data_o(b_edge)
    );

    systolic_array #(.N(N), .DW(DW), .K(K)) u_array (
        .clk_i(clk_i), .rst_i(rst_i), .en_i(en), .clear_i(clear),
        .a_i(a_edge), .b_i(b_edge), .c_o(c_o)
    );
endmodule
