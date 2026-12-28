// skew_feeder.sv: turns one unskewed operand step (N lanes, same k) into the diagonal wavefront
// the array needs. Lane i is 1 + i registers: one edge register, so no source logic sits in front of a
// PE's multiplier, then i cycles of skew. Element k of lane i, loaded on cycle k, is at the array edge
// on cycle k + 1 + i. When load_i is low the lanes take 0, the additive identity, which pads the
// wavefront and flushes the delay lines and the array relays before the next tile.
module skew_feeder #(
    parameter int N  = 2,
    parameter int DW = 8
) (
    input  logic                 clk_i,
    input  logic                 rst_i,
    input  logic                 en_i,           // shift (high for every load_i cycle and with the array)
    input  logic                 load_i,         // data_i is a real operand step this cycle
    input  logic [N-1:0][DW-1:0] data_i,         // step k: lane i carries element (i, k)
    output logic [N-1:0][DW-1:0] data_o          // to the array edge, lane i delayed 1 + i cycles
);
    genvar i;
    generate
        for (i = 0; i < N; i++) begin : gen_lane
            logic [DW-1:0] stage [0:i];         // stage[0] is the edge register
            always_ff @(posedge clk_i) begin
                if (rst_i) begin
                    for (int j = 0; j <= i; j++) stage[j] <= '0;
                end else if (en_i) begin
                    stage[0] <= load_i ? data_i[i] : '0;
                    for (int j = 1; j <= i; j++) stage[j] <= stage[j-1];
                end
            end
            assign data_o[i] = stage[i];
        end
    endgenerate
endmodule
