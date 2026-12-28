// Watches the pins on every clock and sends what it saw to the scoreboard and coverage.
class mac_monitor extends uvm_monitor;
    virtual mac_if #(DW, ACC_W) vif;
    uvm_analysis_port #(mac_item) ap;

    `uvm_component_utils(mac_monitor)

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            mac_item seen;
            @(vif.mon_cb);
            seen = mac_item::type_id::create("seen");
            seen.rst     = vif.mon_cb.rst_i;
            seen.clear   = vif.mon_cb.clear_i;
            seen.en      = vif.mon_cb.en_i;
            seen.a       = vif.mon_cb.a_i;
            seen.b       = vif.mon_cb.b_i;
            seen.acc     = vif.mon_cb.acc_o;
            seen.unknown = $isunknown({vif.mon_cb.rst_i, vif.mon_cb.clear_i, vif.mon_cb.en_i,
                                       vif.mon_cb.a_i, vif.mon_cb.b_i});
            ap.write(seen);
        end
    endtask
endclass
