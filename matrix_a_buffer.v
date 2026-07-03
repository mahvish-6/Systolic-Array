// =============================================================================
// Module      : matrix_a_buffer
// Project     : 8x8 Systolic Array Matrix Multiplier
// Standard    : Verilog-2001
//
// Description:
//   Stores one NxN matrix A and streams its rows to the left edge of the
//   PE array with diagonal skewing.
//
// Why diagonal skewing?
//   In a systolic array, row i of A must enter the array exactly i cycles
//   after row 0.  If all rows entered simultaneously, every PE in column 0
//   would compute A[i][0]*B[0][j] at the same time - which is wrong because
//   PE[i][j] should be computing A[i][k]*B[k][j] for increasing k, and k
//   only advances as the data ripples diagonally down-right.
//   The skew is implemented here without extra FIFOs:  row_out[i] simply
//   reads column (rd_col - i) of row i; for negative or out-of-range indices
//   it outputs 0, which is the natural zero-padding for the pipeline fill/drain.
//
// Write interface:
//   wr_en  + wr_row + wr_col + wr_data  - one element per clock
//   The controller writes all N*N elements before asserting rd_en.
//
// Read interface:
//   rd_en  - when high, rd_col increments each cycle (0 → N inclusive)
//   row_out_flat - N*DATA_WIDTH-bit flat bus.
//     row_out_flat[i*DATA_WIDTH +: DATA_WIDTH]  =  A[i][rd_col - i]
//     (or 0 if rd_col - i is out of [0, N-1])
//
// Timing:
//   rd_col resets to 0 whenever rd_en = 0 (between computations).
//   Valid data window for row i:  rd_col in [i, i+N-1].
//   Total valid stream duration:  2N-1 cycles (diagonal fill + drain).
//
// BUG FIX NOTE (counter width):
//   rd_col must keep counting for as long as the controller holds rd_en high,
//   which is COMPUTE_CYCLES cycles (greater than N, to allow pipeline drain
//   margin). If rd_col is only wide enough to represent N, it silently wraps
//   back to 0 while rd_en is still asserted, causing the buffer to re-stream
//   matrix data and corrupting every PE's accumulation with spurious extra
//   MACs. rd_col is therefore sized generously (8 bits, supports up to 255
//   COMPUTE cycles) rather than tied tightly to N, so it can never wrap
//   within any realistic COMPUTE_CYCLES margin chosen by the controller.
// =============================================================================

`timescale 1ns/1ps

module matrix_a_buffer #(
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
    output wire [N*DATA_WIDTH-1:0]       row_out_flat,  // skewed row outputs

    // Sized generously (8 bits = counts to 255) so it cannot wrap while
    // rd_en is held high for COMPUTE_CYCLES > N. See bug-fix note above.
    output reg  [7:0]                    rd_col         // current column counter
);

    // -------------------------------------------------------------------------
    // Storage: N rows × N columns
    // -------------------------------------------------------------------------
    reg signed [DATA_WIDTH-1:0] mem [0:N-1][0:N-1];

    // Write port
    always @(posedge clk) begin
        if (wr_en)
            mem[wr_row][wr_col] <= wr_data;
    end

    // -------------------------------------------------------------------------
    // Column counter
    //   Resets to 0 when rd_en is deasserted (between compute phases).
    //   Counts from 0 upward during streaming; stops at N (no wrap needed
    //   since the controller deasserts rd_en after 2N-1 valid cycles).
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n)
            rd_col <= 0;
        else if (rd_en)
            rd_col <= rd_col + 1;
        else
            rd_col <= 0;
    end

    // -------------------------------------------------------------------------
    // Skewed output - combinational decode
    //   For row i: present A[i][rd_col - i], or 0 if out of bounds.
    //   skewed_col is a signed comparison; sized to match the 8-bit rd_col
    //   (plus one sign bit) so the subtraction can never truncate/wrap,
    //   regardless of how large rd_col counts during a long COMPUTE phase.
    // -------------------------------------------------------------------------
    genvar gi;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_row_skew
            wire signed [8:0] skewed_col;   // 9 bits: 8-bit rd_col + sign
            assign skewed_col = $signed({1'b0, rd_col}) - $signed(gi);

            assign row_out_flat[gi*DATA_WIDTH +: DATA_WIDTH] =
                (skewed_col >= 0 && skewed_col < N)
                    ? mem[gi][skewed_col[$clog2(N)-1:0]]
                    : {DATA_WIDTH{1'b0}};
        end
    endgenerate

endmodule