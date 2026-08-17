`timescale 1ns/1ps

module pe_array #(
    parameter N          = 8,
    parameter DATA_WIDTH = 16,
    parameter ACC_WIDTH  = 40
)(
    input  wire                       clk,
    input  wire                       rst_n,
    input  wire                       clk_en,

    input  wire [N*DATA_WIDTH-1:0]    A_in_flat,
    input  wire [N*DATA_WIDTH-1:0]    B_in_flat,

    output wire [N*N*ACC_WIDTH-1:0]   result_flat
);

    wire signed [DATA_WIDTH-1:0] A_wire [0:N-1][0:N];
    wire signed [DATA_WIDTH-1:0] B_wire [0:N][0:N-1];
    wire signed [ACC_WIDTH-1:0]  pe_result [0:N-1][0:N-1];

    genvar ei;
    generate
        for (ei = 0; ei < N; ei = ei + 1) begin : gen_edge
            assign A_wire[ei][0] = A_in_flat[ei*DATA_WIDTH +: DATA_WIDTH];
            assign B_wire[0][ei] = B_in_flat[ei*DATA_WIDTH +: DATA_WIDTH];
        end
    endgenerate

    genvar gi, gj;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_row
            for (gj = 0; gj < N; gj = gj + 1) begin : gen_col

                pe #(
                    .DATA_WIDTH (DATA_WIDTH),
                    .ACC_WIDTH  (ACC_WIDTH)
                ) u_pe (
                    .clk             (clk),
                    .rst_n           (rst_n),
                    .clk_en          (clk_en),

                    .A_in            (A_wire[gi][gj]),
                    .A_out           (A_wire[gi][gj+1]),

                    .B_in            (B_wire[gi][gj]),
                    .B_out           (B_wire[gi+1][gj]),

                    .partial_sum_in  ({ACC_WIDTH{1'b0}}),
                    .partial_sum_out (pe_result[gi][gj])
                );

            end
        end
    endgenerate

    genvar ri, rj;
    generate
        for (ri = 0; ri < N; ri = ri + 1) begin : gen_res_r
            for (rj = 0; rj < N; rj = rj + 1) begin : gen_res_c
                assign result_flat[(ri*N+rj)*ACC_WIDTH +: ACC_WIDTH] = pe_result[ri][rj];
            end
        end
    endgenerate

endmodule
