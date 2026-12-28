// Turns each item into one clock of pin values.
class mac_driver extends uvm_driver #(mac_item);
    virtual mac_if #(DW, ACC_W) vif;
    int unsigned driven;

    `uvm_component_utils(mac_driver)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            seq_item_port.get_next_item(req);
            @(vif.drv_cb);
            vif.drv_cb.rst_i   <= req.rst;
            vif.drv_cb.clear_i <= req.clear;
            vif.drv_cb.en_i    <= req.en;
            vif.drv_cb.a_i     <= req.a;
            vif.drv_cb.b_i     <= req.b;
            driven++;
            seq_item_port.item_done();
        end
    endtask
endclass
