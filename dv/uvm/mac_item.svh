// One transaction = one clock of MAC inputs. The monitor also fills in what it saw on acc_o.
class mac_item extends uvm_sequence_item;
    rand bit rst, clear, en;
    rand bit signed [DW-1:0] a, b;

    logic signed [ACC_W-1:0] acc;       // monitor only
    bit                      unknown;   // monitor only: an input pin was X or Z

    // About 70% of clocks do plain work; clears are rare enough for sums to reach K products.
    constraint c_control {
        rst   dist {1 := 1,  0 := 99};
        clear dist {1 := 5,  0 := 95};
        en    dist {1 := 75, 0 := 25};
    }
    constraint c_operands {
        a dist {OP_MIN := 12, 0 := 12, OP_MAX := 12, [OP_MIN+1:-1] :/ 32, [1:OP_MAX-1] :/ 32};
        b dist {OP_MIN := 12, 0 := 12, OP_MAX := 12, [OP_MIN+1:-1] :/ 32, [1:OP_MAX-1] :/ 32};
    }

    `uvm_object_utils(mac_item)

    function new(string name = "mac_item");
        super.new(name);
    endfunction

    // The MAC takes the operands only on an edge with enable and neither reset nor clear.
    function bit accepted();
        return en && !rst && !clear;
    endfunction

    function string convert2string();
        return $sformatf("rst=%0b clear=%0b en=%0b a=%0d b=%0d", rst, clear, en, a, b);
    endfunction
endclass
