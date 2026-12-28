// Base: sends single clocks, starts with a reset, and ends by pushing the last product into acc_o.
class mac_base_seq extends uvm_sequence #(mac_item);
    `uvm_object_utils(mac_base_seq)

    function new(string name = "mac_base_seq");
        super.new(name);
    endfunction

    task send(bit rst, bit clear, bit en, int a, int b);
        req = mac_item::type_id::create("req");
        start_item(req);
        req.rst   = rst;
        req.clear = clear;
        req.en    = en;
        req.a     = a;
        req.b     = b;
        finish_item(req);
    endtask

    task reset();              send(1, 0, 0, 0, 0); endtask
    task clear();              send(0, 1, 0, 0, 0); endtask
    task mult(int a, int b);   send(0, 0, 1, a, b); endtask

    // Paused clocks carry real operands on purpose: the MAC must ignore them.
    task pause(int n);         repeat (n) send(0, 0, 0, 7, 9); endtask
    task flush();              repeat (2) mult(0, 0); endtask

    task pre_body();  repeat (2) reset(); endtask
    task post_body(); flush(); pause(1);  endtask
endclass

// Random clocks, holding the environment's side of the contract: at most K non-zero products per clear.
class mac_random_seq extends mac_base_seq;
    int unsigned n_items = 20_000;

    `uvm_object_utils(mac_random_seq)

    function new(string name = "mac_random_seq");
        super.new(name);
    endfunction

    task body();
        int depth = 0;
        repeat (n_items) begin
            req = mac_item::type_id::create("req");
            start_item(req);
            if (!req.randomize()) `uvm_fatal("SEQ", "randomize failed")
            // Not a constraint: tied to the controls inside randomize(), xsim dropped the dist weights
            // and made nearly every clock a reset.
            // At K products, mostly clear and start a new sum; sometimes keep going with a zero product.
            if (depth >= K && req.accepted() && req.a != 0 && req.b != 0) begin
                if ($urandom_range(3) != 0) req.clear = 1;
                else                        req.b     = 0;
            end
            finish_item(req);
            if (req.rst || req.clear)                            depth = 0;
            else if (req.accepted() && req.a != 0 && req.b != 0) depth++;
        end
        clear();     // post_body sends no non-zero products, but start it from a known depth
    endtask
endclass

// A fixed list of the cases that matter, including the two sums random operands practically never reach.
class mac_corner_seq extends mac_base_seq;
    `uvm_object_utils(mac_corner_seq)

    function new(string name = "mac_corner_seq");
        super.new(name);
    endfunction

    task sum_of(int n, int a, int b);
        clear();
        repeat (n) mult(a, b);
    endtask

    task body();
        int operands[5] = '{OP_MIN, -37, 0, 58, OP_MAX};
        int gaps[3]     = '{1, 3, 5};
        int depths[4]   = '{0, 1, K/2, K};

        // Every operand class against every other, one product at a time.
        foreach (operands[i]) foreach (operands[j]) begin
            sum_of(1, operands[i], operands[j]);
            flush();
        end

        // Pauses with a product in flight, then with only zeros in flight.
        foreach (gaps[i]) begin
            sum_of(2, 11, -13);
            pause(gaps[i]);
            flush();
            pause(gaps[i]);
            flush();
        end

        // Every mix of reset, clear and enable, without and with a product in flight.
        for (int mix = 0; mix < 8; mix++) for (int busy = 0; busy < 2; busy++) begin
            sum_of(3, 21, 5);
            if (!busy) mult(0, 0);
            send(mix[2], mix[1], mix[0], 7, 9);
            flush();
        end

        // Clear, then reset, after 0, 1, some and K products.
        foreach (depths[i]) begin
            sum_of(depths[i], -100, 90);
            clear();
            flush();
            sum_of(depths[i], -100, 90);
            reset();
            flush();
        end

        // The largest and smallest legal sums, then zeros on top: acc_o must not move.
        sum_of(K, OP_MIN, OP_MIN);
        repeat (4) mult(0, 0);
        sum_of(K, OP_MIN, OP_MAX);
        repeat (4) mult(0, 0);
    endtask
endclass
