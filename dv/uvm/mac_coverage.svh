// Which cases happened on the pins while the scoreboard was checking. 57 bins in 5 groups.
// It keeps its own small history, so it doesn't depend on the scoreboard's model.
// The covergroups are the coverage. xsim's bin report needs a paid licence, so hits[] counts the same bins by
// name for run.py to print, and check_phase fails the run if the two disagree.
class mac_coverage extends uvm_subscriber #(mac_item);
    localparam int SUM_MAX = K * OP_MIN * OP_MIN;
    localparam int SUM_MIN = K * OP_MIN * OP_MAX;

    string OPS[5]    = '{"lowest", "neg", "zero", "pos", "highest"};
    int    GAPS[3]   = '{1, 2, 4};
    int    DEPTHS[4] = '{0, 1, 2, K};

    bit started;
    bit in_flight;      // a non-zero product is waiting to be added
    int depth;          // non-zero products since the last clear or reset
    int gap;            // paused clocks in a row
    int hits[string];   // bin name -> times seen, all 57 listed from the start

    // 1. Operands the MAC took: 5 x 5
    covergroup cg_operands with function sample(int a, int b);
        option.per_instance = 1;
        cp_a: coverpoint a {
            option.weight = 0;
            bins lowest = {OP_MIN}; bins neg = {[OP_MIN+1:-1]}; bins zero = {0};
            bins pos = {[1:OP_MAX-1]}; bins highest = {OP_MAX};
        }
        cp_b: coverpoint b {
            option.weight = 0;
            bins lowest = {OP_MIN}; bins neg = {[OP_MIN+1:-1]}; bins zero = {0};
            bins pos = {[1:OP_MAX-1]}; bins highest = {OP_MAX};
        }
        x_operands: cross cp_a, cp_b;
    endgroup

    // 2. Every mix of the controls, without and with a product in flight: 8 x 2
    covergroup cg_control with function sample(bit [2:0] mix, bit busy);
        option.per_instance = 1;
        cp_mix: coverpoint mix {     // {rst, clear, en}
            option.weight = 0;
            bins none = {0};      bins en = {1};      bins clear = {2};     bins clear_en = {3};
            bins rst = {4};       bins rst_en = {5};  bins rst_clear = {6}; bins rst_clear_en = {7};
        }
        cp_busy: coverpoint busy { option.weight = 0; bins empty = {0}; bins in_flight = {1}; }
        x_control: cross cp_mix, cp_busy;
    endgroup

    // 3. Pauses that end with an enabled edge: 3 x 2
    covergroup cg_pause with function sample(int length, bit busy);
        option.per_instance = 1;
        cp_length: coverpoint length {
            option.weight = 0;
            bins one = {1}; bins two_three = {[2:3]}; bins four_up = {[4:$]};
        }
        cp_busy: coverpoint busy { option.weight = 0; bins empty = {0}; bins in_flight = {1}; }
        x_pause: cross cp_length, cp_busy;
    endgroup

    // 4. How deep the sum was when a clear or a reset hit it: 4 x 2
    covergroup cg_depth with function sample(int products, bit by_reset);
        option.per_instance = 1;
        cp_depth: coverpoint products {
            option.weight = 0;
            bins none = {0}; bins one = {1}; bins some = {[2:K-1]}; bins full = {K};
        }
        cp_event: coverpoint by_reset { option.weight = 0; bins by_clear = {0}; bins by_reset = {1}; }
        x_depth: cross cp_depth, cp_event;
    endgroup

    // 5. The two ends of the legal range seen on acc_o: 2
    covergroup cg_extremes with function sample(int acc);
        option.per_instance = 1;
        cp_acc: coverpoint acc { bins highest_sum = {SUM_MAX}; bins lowest_sum = {SUM_MIN}; }
    endgroup

    `uvm_component_utils(mac_coverage)

    function new(string name, uvm_component parent);
        super.new(name, parent);
        cg_operands = new();
        cg_control  = new();
        cg_pause    = new();
        cg_depth    = new();
        cg_extremes = new();
        foreach (OPS[i]) foreach (OPS[j]) hits[{"operands.a_", OPS[i], ".b_", OPS[j]}] = 0;
        for (int busy = 0; busy < 2; busy++) begin
            for (int mix = 0; mix < 8; mix++) hits[control_name(3'(mix), busy[0])] = 0;
            foreach (GAPS[i]) hits[pause_name(GAPS[i], busy[0])] = 0;
        end
        for (int by_reset = 0; by_reset < 2; by_reset++)
            foreach (DEPTHS[i]) hits[depth_name(DEPTHS[i], by_reset[0])] = 0;
        hits["extremes.highest_sum"] = 0;
        hits["extremes.lowest_sum"]  = 0;
    endfunction

    static function string op_name(int x);
        if (x == OP_MIN) return "lowest";
        if (x == OP_MAX) return "highest";
        return (x == 0) ? "zero" : (x < 0) ? "neg" : "pos";
    endfunction

    static function string busy_name(bit busy);
        return busy ? "in_flight" : "empty";
    endfunction

    static function string control_name(bit [2:0] mix, bit busy);
        return $sformatf("control.rst%0b_clear%0b_en%0b.%s", mix[2], mix[1], mix[0], busy_name(busy));
    endfunction

    static function string pause_name(int length, bit busy);
        return {"pause.", (length == 1) ? "one" : (length <= 3) ? "two_three" : "four_up", ".", busy_name(busy)};
    endfunction

    static function string depth_name(int products, bit by_reset);
        return {"depth.", (products == 0) ? "none" : (products == 1) ? "one" : (products < K) ? "some" : "full",
                by_reset ? ".by_reset" : ".by_clear"};
    endfunction

    function void write(mac_item t);
        if (started) begin
            cg_control.sample({t.rst, t.clear, t.en}, in_flight);
            hits[control_name({t.rst, t.clear, t.en}, in_flight)]++;
            if (!$isunknown(t.acc)) begin
                cg_extremes.sample(int'(t.acc));
                if (int'(t.acc) == SUM_MAX) hits["extremes.highest_sum"]++;
                if (int'(t.acc) == SUM_MIN) hits["extremes.lowest_sum"]++;
            end
            if (t.rst || t.clear) begin
                cg_depth.sample(depth, t.rst);
                hits[depth_name(depth, t.rst)]++;
            end
            if (t.accepted()) begin
                cg_operands.sample(int'(t.a), int'(t.b));
                hits[{"operands.a_", op_name(int'(t.a)), ".b_", op_name(int'(t.b))}]++;
                if (gap > 0) begin
                    cg_pause.sample(gap, in_flight);
                    hits[pause_name(gap, in_flight)]++;
                end
            end
        end

        if (t.rst) started = 1;
        if (t.rst || t.clear) begin
            in_flight = 0;
            depth     = 0;
            gap       = 0;
        end
        else if (t.en) begin
            in_flight = (t.a != 0) && (t.b != 0);
            depth    += in_flight;
            gap       = 0;
        end
        else gap++;
    endfunction

    // Percent of the 57 bins, from the covergroups.
    function real percent();
        return (25*cg_operands.get_inst_coverage() + 16*cg_control.get_inst_coverage()
              +  6*cg_pause.get_inst_coverage()    +  8*cg_depth.get_inst_coverage()
              +  2*cg_extremes.get_inst_coverage()) / 57.0;
    endfunction

    function void check_phase(uvm_phase phase);
        int  hit = 0;
        real gap_percent;
        foreach (hits[name]) hit += (hits[name] > 0);
        gap_percent = percent() - 100.0*hit/57.0;
        if (hits.num() != 57 || gap_percent > 0.1 || gap_percent < -0.1)
            `uvm_error("COVERAGE", $sformatf("covergroups say %0.1f%%, named bins say %0d of %0d",
                                             percent(), hit, hits.num()))
    endfunction

    // run.py adds these up over all runs.
    function void report_phase(uvm_phase phase);
        foreach (hits[name]) $display("BIN %s %0d", name, hits[name]);
    endfunction
endclass
