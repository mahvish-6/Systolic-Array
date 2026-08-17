`timescale 1ns/1ps

module pe #(
    parameter DATA_WIDTH = 16,
    parameter ACC_WIDTH  = 40
)(
    input wire                          clk,
    input wire                          rst_n,
    input wire                          clk_en,

    input wire signed [DATA_WIDTH-1:0]  A_in,
    input wire signed [DATA_WIDTH-1:0]  B_in,
    input wire signed [ACC_WIDTH-1:0]   partial_sum_in,

    output wire signed [DATA_WIDTH-1:0] A_out,
    output wire signed [DATA_WIDTH-1:0] B_out,
    output wire signed [ACC_WIDTH-1:0]  partial_sum_out
);

    reg signed [DATA_WIDTH-1:0] A_reg;
    reg signed [DATA_WIDTH-1:0] B_reg;
    reg signed [ACC_WIDTH-1:0]  acc_reg;

    wire signed [2*DATA_WIDTH-1:0] product;
    assign product = A_reg * B_reg;

    always @(posedge clk) begin
        if (!rst_n)
            A_reg <= {DATA_WIDTH{1'b0}};
        else if (clk_en)
            A_reg <= A_in;
    end

    always @(posedge clk) begin
        if (!rst_n)
            B_reg <= {DATA_WIDTH{1'b0}};
        else if (clk_en)
            B_reg <= B_in;
    end

    always @(posedge clk) begin
        if (!rst_n)
            acc_reg <= {ACC_WIDTH{1'b0}};
        else if (clk_en)
            acc_reg <= acc_reg +
                       {{(ACC_WIDTH - 2*DATA_WIDTH){product[2*DATA_WIDTH-1]}}, product};
    end

    assign A_out = A_reg;
    assign B_out = B_reg;
    assign partial_sum_out = acc_reg;

endmodule
