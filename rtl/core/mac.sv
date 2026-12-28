// mac.sv: signed DW x DW multiply, product register, wide accumulator (synchronous clear + enable).
// A product reaches acc_o on the second enabled edge after its operands: the first edge stores a*b, the
// second adds it. clear_i zeroes both registers, so a product in flight is dropped too.
(* use_dsp = "yes" *)                      // Vivado: DSP48 even at small DW, both registers fit inside it
module mac #(
    parameter int DW = 8,
    parameter int K = 8,
    localparam int ACC_W = tmac_pkg::acc_w(DW, K)
) (
    input logic clk_i, 
    input logic rst_i,
    input logic signed [DW-1:0] a_i,
    input logic signed [DW-1:0] b_i,
    input logic clear_i,
    input logic en_i,
    output logic signed [ACC_W-1:0] acc_o
);
    logic signed [2*DW-1:0] prod;

    always_ff @(posedge clk_i) begin
        if (rst_i || clear_i) begin
            prod  <= '0;
            acc_o <= '0;
        end
        else if (en_i) begin
            prod  <= a_i*b_i;
            acc_o <= acc_o + ACC_W'(prod);
        end
    end

    `ifdef FORMAL
    // Assumption: at most K non-zero products between clears. Zero products are free, because the
    // engine keeps en_i high after the K real steps while the feeders send zeros.
    localparam int F_ACC_W = ACC_W + 5;
    localparam int F_CNT_W = $clog2(K + 1) + 2;
    logic f_past_valid = 1'b0;
    logic signed [2*DW-1:0]    f_prod;          // the product in flight, kept separately from prod
    logic signed [F_ACC_W-1:0] f_acc_wide;      // the sum of those, too wide to overflow
    logic signed [F_CNT_W-1:0] f_depth;         // non-zero products accepted since the clear
    logic signed [F_CNT_W-1:0] f_added;         // of those, how many are in the accumulator
    initial assume(rst_i);

    always_ff @(posedge clk_i) begin
        f_past_valid <= 1'b1;
        if (rst_i || clear_i) begin
            f_prod     <= '0;
            f_acc_wide <= '0;
            f_depth    <= '0;
            f_added    <= '0;
        end
        else if (en_i) begin
            f_prod     <= a_i*b_i;
            f_acc_wide <= f_acc_wide + F_ACC_W'(f_prod);
            if (a_i != 0 && b_i != 0) f_depth <= f_depth + 1'b1;
            f_added    <= f_depth;
        end
        assume (f_depth <= K);

        if (f_past_valid) begin
            assert (f_prod == prod);
            assert (f_acc_wide == acc_o);
            assert (f_added >= 0);
            assert (f_depth == f_added + ((prod != 0) ? 1 : 0));
            assert ((prod >= -(2**((2*DW) - 2))) && (prod <= (2**((2*DW) - 2))));
            assert ((f_acc_wide >= -(2**((2*DW) - 2))*f_added) && (f_acc_wide <= (2**((2*DW) - 2))*f_added));
            cover (f_added == K && acc_o == K*(2**((2*DW) - 2)));
        end
    end
    `endif
endmodule
