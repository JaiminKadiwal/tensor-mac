// mac_uvm_pkg.sv: the UVM bench for rtl/core/mac.sv, one class per file, in dependency order.
package mac_uvm_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    localparam int DW     = 8;
    localparam int K      = 8;
    localparam int ACC_W  = tmac_pkg::acc_w(DW, K);     // the port's width; the model uses plain ints
    localparam int OP_MIN = -(2**(DW-1));
    localparam int OP_MAX = 2**(DW-1) - 1;

    `include "mac_item.svh"
    `include "mac_sequences.svh"
    `include "mac_driver.svh"
    `include "mac_monitor.svh"
    `include "mac_agent.svh"
    `include "mac_scoreboard.svh"
    `include "mac_coverage.svh"
    `include "mac_env.svh"
    `include "mac_tests.svh"
endpackage
