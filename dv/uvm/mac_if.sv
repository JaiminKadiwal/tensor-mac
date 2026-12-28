// mac_if.sv: the MAC's pins plus the one place that says when the bench touches them.
// Outputs change 1 ns after the rising edge, inputs are read just before it, so nothing races the DUT.
interface mac_if #(parameter int DW = 8, parameter int ACC_W = 19) (input logic clk_i);
    logic                    rst_i;
    logic                    clear_i;
    logic                    en_i;
    logic signed [DW-1:0]    a_i;
    logic signed [DW-1:0]    b_i;
    logic signed [ACC_W-1:0] acc_o;

    clocking drv_cb @(posedge clk_i);
        default output #1ns;
        output rst_i, clear_i, en_i, a_i, b_i;
    endclocking

    // One sample holds the inputs this edge is about to take and the acc_o left by earlier edges.
    clocking mon_cb @(posedge clk_i);
        default input #1step;
        input rst_i, clear_i, en_i, a_i, b_i, acc_o;
    endclocking
endinterface
