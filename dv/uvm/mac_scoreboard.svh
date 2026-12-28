// What docs/interfaces.md promises, in plain integers that can't overflow at these sizes:
// an enabled edge adds the waiting product to the sum, then the new product waits.
class mac_model;
    int sum;
    int waiting[$];     // products taken but not yet in the sum: never more than one
    int depth;          // non-zero products taken since the last clear or reset

    function void step(mac_item t);
        if (t.rst || t.clear) begin
            sum   = 0;
            depth = 0;
            waiting.delete();
        end
        else if (t.en) begin
            if (waiting.size() > 0) sum += waiting.pop_front();
            waiting.push_back(int'(t.a) * int'(t.b));
            if (t.a != 0 && t.b != 0) depth++;
        end
    endfunction
endclass

// Compares acc_o with the model on every clock after the first reset.
class mac_scoreboard extends uvm_subscriber #(mac_item);
    mac_model    model = new();
    mac_item     last[$];           // the two clocks before this one, for error messages
    bit          started;
    int unsigned checks;
    int unsigned mismatches;
    int unsigned stimulus = 1;      // fingerprint of every input seen, to show that seeds differ

    `uvm_component_utils(mac_scoreboard)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function string history();
        foreach (last[i]) history = {history, "[", last[i].convert2string(), "] "};
    endfunction

    // The sampled acc_o comes from earlier edges, so compare first, then step the model.
    function void write(mac_item t);
        if (started) begin
            checks++;
            if (t.unknown) `uvm_error("X_INPUT", {"input pin is X or Z: ", t.convert2string()})
            if ($isunknown(t.acc) || int'(t.acc) != model.sum) begin
                mismatches++;
                `uvm_error("MISMATCH", $sformatf("expected acc_o=%0d, got %0d; last two edges took %s", model.sum, t.acc, history()))
            end
        end
        stimulus = stimulus * 1000003 + {t.rst, t.clear, t.en, t.a, t.b};
        if (t.rst) started = 1;
        model.step(t);
        last.push_back(t);
        if (last.size() > 2) void'(last.pop_front());
        if (started && model.depth > K)
            `uvm_error("ILLEGAL", $sformatf("test sent more than %0d non-zero products after a clear", K))
    endfunction
endclass
