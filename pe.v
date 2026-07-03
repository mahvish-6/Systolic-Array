// =============================================================================
// Module      : pe  (Processing Element)
// Project     : 8x8 Systolic Array Matrix Multiplier
// Author      : RTL Design Project
// Standard    : Verilog-2001
//
// Description:
//   Single processing element. Performs one signed multiply-accumulate (MAC)
//   per clock cycle. Designed to tile into an NxN systolic array.
//
//   Data flow:
//     A values enter from the left, register inside the PE, then pass right.
//     B values enter from the top,  register inside the PE, then pass down.
//     The product A_reg * B_reg is added to acc_reg every enabled cycle.
//
// Port list:
//   clk             - Rising-edge clock
//   rst_n           - Active-low SYNCHRONOUS reset (clears all registers)
//   clk_en          - Clock enable; when 0, all registers freeze
//   A_in            - A data arriving from the left neighbour
//   B_in            - B data arriving from the top  neighbour
//   partial_sum_in  - Reserved (tied to 0 at array boundary; kept for extensibility)
//   A_out           - A forwarded to the right neighbour (registered)
//   B_out           - B forwarded to the bottom neighbour (registered)
//   partial_sum_out - Running accumulated dot-product (combinational read of acc_reg)
//
// Why each register exists:
//   A_reg  : Holds A for exactly one cycle before forwarding.
//            This is the "systolic" property - every value moves exactly one
//            PE per clock, with no combinational chain that could glitch or
//            cause hold-time violations across the array.
//   B_reg  : Same role for B in the vertical direction.
//   acc_reg: Accumulates the dot-product sum over N cycles.
//            Must be a register to hold state between cycles.
//   A_out / B_out registers: The forwarded outputs are also registered so that
//            the routing between PEs is always register-to-register
//            (clean setup/hold relationship regardless of array size).
//
// Timing (N = array dimension):
//   Latency  per PE  : 2 cycles (1 for A/B capture, 1 for multiply-add)
//   Throughput       : 1 MAC per cycle once pipeline is full
//   Total per NxN   : 2N-1 cycles for all partial products to settle
//
// Hardware resources (approximate, per PE, Xilinx/Intel FPGA):
//   1 x DSP slice  (18x18 signed multiplier)
//   1 x 40-bit adder (~10 LUTs if not absorbed into DSP)
//   A_reg  : 16 FFs
//   B_reg  : 16 FFs
//   acc_reg: 40 FFs
//   A_out  : 16 FFs
//   B_out  : 16 FFs
// =============================================================================

`timescale 1ns/1ps

module pe #(
    parameter DATA_WIDTH = 16,   // Bit-width of A and B inputs (signed)
    parameter ACC_WIDTH  = 40    // Bit-width of accumulator.
                                 // Must be >= 2*DATA_WIDTH + ceil(log2(N))
                                 // For N=8: 32+3=35; use 40 for margin.
)(
    input  wire                          clk,
    input  wire                          rst_n,
    input  wire                          clk_en,

    input  wire signed [DATA_WIDTH-1:0]  A_in,
    input  wire signed [DATA_WIDTH-1:0]  B_in,
    input  wire signed [ACC_WIDTH-1:0]   partial_sum_in,   // reserved, tie to 0

    output reg  signed [DATA_WIDTH-1:0]  A_out,
    output reg  signed [DATA_WIDTH-1:0]  B_out,
    output wire signed [ACC_WIDTH-1:0]   partial_sum_out
);

    // -------------------------------------------------------------------------
    // Internal registers
    // -------------------------------------------------------------------------
    reg signed [DATA_WIDTH-1:0]   A_reg;
    reg signed [DATA_WIDTH-1:0]   B_reg;
    reg signed [ACC_WIDTH-1:0]    acc_reg;

    // -------------------------------------------------------------------------
    // Combinational multiply
    // Declared as a wire so synthesis clearly sees a dedicated multiplier.
    // The product is 2*DATA_WIDTH bits; we sign-extend it to ACC_WIDTH before adding.
    // -------------------------------------------------------------------------
    wire signed [2*DATA_WIDTH-1:0] product;
    assign product = A_reg * B_reg;

    // -------------------------------------------------------------------------
    // A pipeline register  - capture and forward
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n)       A_reg <= {DATA_WIDTH{1'b0}};
        else if (clk_en)  A_reg <= A_in;
    end

    // -------------------------------------------------------------------------
    // B pipeline register  - capture and forward
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n)       B_reg <= {DATA_WIDTH{1'b0}};
        else if (clk_en)  B_reg <= B_in;
    end

    // -------------------------------------------------------------------------
    // Accumulator
    // Sign-extend product from 2*DATA_WIDTH to ACC_WIDTH before adding.
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n)
            acc_reg <= {ACC_WIDTH{1'b0}};
        else if (clk_en)
            acc_reg <= acc_reg
                       + {{(ACC_WIDTH - 2*DATA_WIDTH){product[2*DATA_WIDTH-1]}}, product};
    end

    // -------------------------------------------------------------------------
    // Output forwarding registers
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            A_out <= {DATA_WIDTH{1'b0}};
            B_out <= {DATA_WIDTH{1'b0}};
        end else if (clk_en) begin
            A_out <= A_reg;
            B_out <= B_reg;
        end
    end

    // Accumulated result is always readable (combinational)
    assign partial_sum_out = acc_reg;

endmodule