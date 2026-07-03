// =============================================================================
// Module      : output_buffer
// Project     : 8x8 Systolic Array Matrix Multiplier
// Standard    : Verilog-2001
//
// Description:
//   Captures all N*N accumulated results from the PE array in one clock cycle
//   (when capture_en is asserted) and provides synchronous sequential readout.
//
// Capture:
//   All PEs finish accumulating simultaneously (they all receive N products
//   over the same 2N-1 cycle window).  The controller asserts capture_en for
//   exactly one cycle after COMPUTE ends, latching all 64 values atomically.
//
// Readout:
//   Sequential: drive rd_addr = row*N + col, assert rd_en for one cycle.
//   rd_data appears one clock after rd_en (synchronous RAM read style).
//
// Port encoding:
//   data_in_flat[(r*N+c)*ACC_WIDTH +: ACC_WIDTH]  =  C[r][c]
//   Same encoding as pe_array result_flat.
// =============================================================================

`timescale 1ns/1ps

module output_buffer #(
    parameter N         = 8,
    parameter ACC_WIDTH = 40
)(
    input  wire                          clk,
    input  wire                          rst_n,

    // Capture port
    input  wire                          capture_en,
    input  wire [N*N*ACC_WIDTH-1:0]      data_in_flat,

    // Read port
    input  wire                          rd_en,
    input  wire [$clog2(N*N)-1:0]        rd_addr,
    output reg  signed [ACC_WIDTH-1:0]   rd_data,

    // Handshake
    output reg                           capture_done   // 1-cycle pulse after capture
);

    // Flat storage: N*N entries
    reg signed [ACC_WIDTH-1:0] mem [0:N*N-1];

    integer idx;

    // Capture all values on one rising edge
    always @(posedge clk) begin
        if (!rst_n) begin
            capture_done <= 1'b0;
            for (idx = 0; idx < N*N; idx = idx + 1)
                mem[idx] <= {ACC_WIDTH{1'b0}};
        end else begin
            capture_done <= 1'b0;   // pulse, not level
            if (capture_en) begin
                for (idx = 0; idx < N*N; idx = idx + 1)
                    mem[idx] <= data_in_flat[idx*ACC_WIDTH +: ACC_WIDTH];
                capture_done <= 1'b1;
            end
        end
    end

    // Synchronous read
    always @(posedge clk) begin
        if (!rst_n)
            rd_data <= {ACC_WIDTH{1'b0}};
        else if (rd_en)
            rd_data <= mem[rd_addr];
    end

endmodule