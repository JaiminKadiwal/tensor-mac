// Each test picks a sequence. Choose one with +UVM_TESTNAME.
virtual class mac_base_test extends uvm_test;
    mac_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    pure virtual function mac_base_seq make_seq();

    function void build_phase(uvm_phase phase);
        uvm_report_server server = uvm_report_server::get_server();
        super.build_phase(phase);
        env = mac_env::type_id::create("env", this);
        server.set_max_quit_count(10);          // a broken MAC fails on nearly every clock
        uvm_top.set_timeout(10ms, 0);
    endfunction

    task run_phase(uvm_phase phase);
        mac_base_seq seq = make_seq();
        phase.raise_objection(this);
        seq.start(env.agent.sequencer);
        #35ns;                                  // off the clock edge; let the monitor sample the last item
        phase.drop_objection(this);
    endtask
endclass

class mac_random_test extends mac_base_test;
    `uvm_component_utils(mac_random_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function mac_base_seq make_seq();
        mac_random_seq seq = mac_random_seq::type_id::create("seq");
        return seq;
    endfunction
endclass

class mac_corner_test extends mac_base_test;
    `uvm_component_utils(mac_corner_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function mac_base_seq make_seq();
        mac_corner_seq seq = mac_corner_seq::type_id::create("seq");
        return seq;
    endfunction
endclass
