// The three blocks that deal with the MAC's pins, and the interface handed to two of them.
class mac_agent extends uvm_agent;
    uvm_sequencer #(mac_item) sequencer;
    mac_driver                driver;
    mac_monitor               monitor;

    `uvm_component_utils(mac_agent)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sequencer = uvm_sequencer#(mac_item)::type_id::create("sequencer", this);
        driver    = mac_driver::type_id::create("driver", this);
        monitor   = mac_monitor::type_id::create("monitor", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        virtual mac_if #(DW, ACC_W) vif;
        if (!uvm_config_db#(virtual mac_if #(DW, ACC_W))::get(this, "", "vif", vif))
            `uvm_fatal("AGENT", "no mac_if in the config db")
        driver.vif  = vif;
        monitor.vif = vif;
        driver.seq_item_port.connect(sequencer.seq_item_export);
    endfunction
endclass
