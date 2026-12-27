// skew_feeder.sv: turns one unskewed operand step (N lanes, same k) into the diagonal wavefront
// the array needs. Lane i is delayed by i cycles, so element k of lane i reaches the array edge
// at cycle i + k. When load_i is low the lanes take 0, the additive identity, which pads the
// wavefront and flushes the delay lines and the array relays before the next tile.
module skew_feeder #(
    parameter int N  = 2,
    parameter int DW = 8
) (
    /* verilator lint_off UNUSEDSIGNAL */      // at N = 1 there are no delay registers
    input  logic                 clk_i,
    input  logic                 rst_i,
    input  logic                 en_i,           // shift (same enable as the array)
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic                 load_i,         // data_i is a real operand step this cycle
    input  logic [N-1:0][DW-1:0] data_i,         // step k: lane i carries element (i, k)
    output logic [N-1:0][DW-1:0] data_o          // to the array edge, lane i delayed i cycles
);
    genvar i;
    generate
        for (i = 0; i < N; i++) begin : gen_lane
            logic [DW-1:0] lane_in;
            assign lane_in = load_i ? data_i[i] : '0;

            if (i == 0) begin : gen_direct
                assign data_o[i] = lane_in;      // lane 0 has no delay
            end else begin : gen_delay
                logic [DW-1:0] stage [0:i-1];   // i registers in a row
                always_ff @(posedge clk_i) begin
                    if (rst_i) begin
                        for (int j = 0; j < i; j++) stage[j] <= '0;
                    end else if (en_i) begin
                        stage[0] <= lane_in;
                        for (int j = 1; j < i; j++) stage[j] <= stage[j-1];
                    end
                end
                assign data_o[i] = stage[i-1];
            end
        end
    endgenerate
endmodule
