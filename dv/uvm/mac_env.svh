// The agent and its two listeners.
class mac_env extends uvm_env;
    mac_agent      agent;
    mac_scoreboard scoreboard;
    mac_coverage   coverage;

    `uvm_component_utils(mac_env)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agent      = mac_agent::type_id::create("agent", this);
        scoreboard = mac_scoreboard::type_id::create("scoreboard", this);
        coverage   = mac_coverage::type_id::create("coverage", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        agent.monitor.ap.connect(scoreboard.analysis_export);
        agent.monitor.ap.connect(coverage.analysis_export);
    endfunction

    // A pass must mean every driven clock was compared. One more than driven: the first item only starts the
    // checks, and the 35 ns tail of the test adds two samples of the idle last item.
    function void check_phase(uvm_phase phase);
        if (scoreboard.checks == 0)
            `uvm_error("NO_CHECKS", "the scoreboard compared nothing")
        else if (scoreboard.checks != agent.driver.driven + 1)
            `uvm_error("LOST", $sformatf("%0d clocks driven, only %0d checked", agent.driver.driven, scoreboard.checks))
    endfunction

    // run.py reads this line.
    function void report_phase(uvm_phase phase);
        `uvm_info("RESULT", $sformatf("test=%s stimulus=%08h checks=%0d mismatches=%0d coverage=%0.1f",
                  uvm_top.find("uvm_test_top").get_type_name(), scoreboard.stimulus, scoreboard.checks, scoreboard.mismatches, coverage.percent()), UVM_NONE)
    endfunction
endclass
