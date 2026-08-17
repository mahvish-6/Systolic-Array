`timescale 1ns/1ps

module matrix_b_buffer #(
    parameter N          = 8,
    parameter DATA_WIDTH = 16
)(
    input  wire                          clk,
    input  wire                          rst_n,

    input  wire                          wr_en,
    input  wire [$clog2(N)-1:0]          wr_row,
    input  wire [$clog2(N)-1:0]          wr_col,
    input  wire signed [DATA_WIDTH-1:0]  wr_data,

    input  wire                          rd_en,
    output wire [N*DATA_WIDTH-1:0]       col_out_flat,

    output reg [7:0]                     rd_row
);

    reg signed [DATA_WIDTH-1:0] mem [0:N-1][0:N-1];

    always @(posedge clk) begin
        if (wr_en)
            mem[wr_row][wr_col] <= wr_data;
    end

    always @(posedge clk) begin
        if (!rst_n)
            rd_row <= 0;
        else if (rd_en)
            rd_row <= rd_row + 1;
        else
            rd_row <= 0;
    end

    genvar gj;

    generate
        for (gj = 0; gj < N; gj = gj + 1) begin : gen_col_skew

            wire signed [8:0] skewed_row;

            assign skewed_row =
                $signed({1'b0, rd_row}) - $signed(gj);

            assign col_out_flat[gj*DATA_WIDTH +: DATA_WIDTH] =
                (skewed_row >= 0 && skewed_row < N)
                    ? mem[skewed_row[$clog2(N)-1:0]][gj]
                    : {DATA_WIDTH{1'b0}};

        end
    endgenerate

endmodule
