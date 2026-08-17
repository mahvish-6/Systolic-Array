`timescale 1ns/1ps

module matrix_a_buffer #(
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
    output wire [N*DATA_WIDTH-1:0]       row_out_flat,

    output reg  [7:0]                    rd_col
);

    reg signed [DATA_WIDTH-1:0] mem [0:N-1][0:N-1];

    always @(posedge clk) begin
        if (wr_en)
            mem[wr_row][wr_col] <= wr_data;
    end

    always @(posedge clk) begin
        if (!rst_n)
            rd_col <= 0;
        else if (rd_en)
            rd_col <= rd_col + 1;
        else
            rd_col <= 0;
    end

    genvar gi;

    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_row_skew

            wire signed [8:0] skewed_col;

            assign skewed_col = $signed({1'b0, rd_col}) - $signed(gi);

            assign row_out_flat[gi*DATA_WIDTH +: DATA_WIDTH] =
                (skewed_col >= 0 && skewed_col < N)
                    ? mem[gi][skewed_col[$clog2(N)-1:0]]
                    : {DATA_WIDTH{1'b0}};

        end
    endgenerate

endmodule
