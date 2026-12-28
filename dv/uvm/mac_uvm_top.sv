// mac_uvm_top.sv: clock, interface, MAC, and the call that starts the test named by +UVM_TESTNAME.
`timescale 1ns/1ps
module mac_uvm_top;
    import uvm_pkg::*;
    import mac_uvm_pkg::*;

    logic clk = 1'b0;
    always #5 clk = ~clk;

    mac_if #(DW, ACC_W) vif (.clk_i(clk));

    mac #(.DW(DW), .K(K)) dut (
        .clk_i(clk), .rst_i(vif.rst_i), .a_i(vif.a_i), .b_i(vif.b_i),
        .clear_i(vif.clear_i), .en_i(vif.en_i), .acc_o(vif.acc_o)
    );

    initial begin
        uvm_config_db#(virtual mac_if #(DW, ACC_W))::set(null, "uvm_test_top.env.agent", "vif", vif);
        run_test();
    end
endmodule
