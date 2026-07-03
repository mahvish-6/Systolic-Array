// =============================================================================
// Module      : matrix_b_buffer
// Project     : 8x8 Systolic Array Matrix Multiplier
// Standard    : Verilog-2001
//
// Description:
//   Stores one NxN matrix B and streams its columns to the top edge of the
//   PE array with diagonal skewing - symmetric to matrix_a_buffer.
//
// Why skewing for B?
//   Column j of B must enter the PE array j cycles later than column 0.
//   This ensures B[k][j] meets A[i][k] at PE[i][j] on the same clock cycle.
//   Without this stagger, every PE in row 0 would see B[0][j] simultaneously,
//   not the correct B[k][j] for each accumulation step k.
//
// Read interface:
//   col_out_flat[j*DATA_WIDTH +: DATA_WIDTH]  =  B[rd_row - j][j]
//   (or 0 if rd_row - j is out of [0, N-1])
//
// BUG FIX NOTE (counter width):
//   Same issue as matrix_a_buffer: rd_row must count for COMPUTE_CYCLES
//   cycles (which exceeds N for pipeline-drain margin), so it is sized to
//   8 bits rather than tied tightly to N. A narrower counter silently wraps
//   while rd_en is still high, re-streaming matrix B and corrupting every
//   PE's accumulation with spurious extra MACs.
// =============================================================================

`timescale 1ns/1ps

module matrix_b_buffer #(
    parameter N          = 8,
    parameter DATA_WIDTH = 16
)(
    input  wire                          clk,
    input  wire                          rst_n,

    // Write port
    input  wire                          wr_en,
    input  wire [$clog2(N)-1:0]          wr_row,
    input  wire [$clog2(N)-1:0]          wr_col,
    input  wire signed [DATA_WIDTH-1:0]  wr_data,

    // Read / stream port
    input  wire                          rd_en,
    output wire [N*DATA_WIDTH-1:0]       col_out_flat,  // skewed column outputs

    // 8 bits - wide enough to never wrap during COMPUTE_CYCLES. See bug-fix
    // note above.
    output reg  [7:0]                    rd_row         // current row counter
);

    reg signed [DATA_WIDTH-1:0] mem [0:N-1][0:N-1];

    always @(posedge clk) begin
        if (wr_en)
            mem[wr_row][wr_col] <= wr_data;
    end

    // Row counter - same logic as A buffer's column counter
    always @(posedge clk) begin
        if (!rst_n)
            rd_row <= 0;
        else if (rd_en)
            rd_row <= rd_row + 1;
        else
            rd_row <= 0;
    end

    // Skewed column output - symmetric to A buffer
    genvar gj;
    generate
        for (gj = 0; gj < N; gj = gj + 1) begin : gen_col_skew
            wire signed [8:0] skewed_row;   // 9 bits: 8-bit rd_row + sign
            assign skewed_row = $signed({1'b0, rd_row}) - $signed(gj);

            assign col_out_flat[gj*DATA_WIDTH +: DATA_WIDTH] =
                (skewed_row >= 0 && skewed_row < N)
                    ? mem[skewed_row[$clog2(N)-1:0]][gj]
                    : {DATA_WIDTH{1'b0}};
        end
    endgenerate

endmodule