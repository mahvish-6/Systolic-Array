// =============================================================================
// Module      : pe_array
// Project     : 8x8 Systolic Array Matrix Multiplier
// Standard    : Verilog-2001
//
// Description:
//   Instantiates an NxN grid of processing elements using nested generate
//   loops.  All 64 PEs (for N=8) are created by two generate for-loops;
//   no PE is ever instantiated manually.
//
// Data flow:
//   ┌───────────────────────────────────────┐
//   │  B[0]  B[1]  B[2] ... B[N-1]  ← top edge (from matrix_b_buffer)
//   │   ↓     ↓     ↓         ↓
//   │ A[0]→ PE00→ PE01→ ... → PE0(N-1)
//   │        ↓     ↓              ↓
//   │ A[1]→ PE10→ PE11→ ... → PE1(N-1)
//   │        ↓                    ↓
//   │  ...        ...         ...
//   │        ↓                    ↓
//   │ A[N-1]→PE(N-1)0→...→ PE(N-1)(N-1)
//   └───────────────────────────────────────┘
//
//   A_in_flat[i*DW +: DW]  feeds the left edge of row i  → PE[i][0].A_in
//   B_in_flat[j*DW +: DW]  feeds the top  edge of col j  → PE[0][j].B_in
//
// Internal wiring (2D arrays - allowed inside the module, just not as ports):
//   A_wire[i][j]  : A value entering PE[i][j] from the left
//   B_wire[i][j]  : B value entering PE[i][j] from the top
//
// Connectivity rules:
//   PE[i][j].A_in  ← (j==0) ? A_in_flat[i]      : PE[i][j-1].A_out
//   PE[i][j].B_in  ← (i==0) ? B_in_flat[j]      : PE[i-1][j].B_out
//   PE[i][j].A_out → A_wire[i][j+1]  (right)
//   PE[i][j].B_out → B_wire[i+1][j]  (down)
//
// Result encoding:
//   result_flat[(r*N+c)*ACC_WIDTH +: ACC_WIDTH]  =  C[r][c]
// =============================================================================

`timescale 1ns/1ps

module pe_array #(
    parameter N          = 8,
    parameter DATA_WIDTH = 16,
    parameter ACC_WIDTH  = 40
)(
    input  wire                       clk,
    input  wire                       rst_n,
    input  wire                       clk_en,

    // Flat input buses (Verilog-2001 compliant - no unpacked array ports)
    input  wire [N*DATA_WIDTH-1:0]    A_in_flat,    // left-edge A inputs
    input  wire [N*DATA_WIDTH-1:0]    B_in_flat,    // top-edge  B inputs

    // Flat result bus
    output wire [N*N*ACC_WIDTH-1:0]   result_flat
);

    // -------------------------------------------------------------------------
    // Internal 2D wire routing arrays
    // A_wire[row][col]:  A entering PE[row][col].  Index 0 = left-edge input.
    // B_wire[row][col]:  B entering PE[row][col].  Index 0 = top-edge input.
    // Size N+1 on the "exit" dimension so PE[i][N-1].A_out has a sink wire.
    // -------------------------------------------------------------------------
    wire signed [DATA_WIDTH-1:0] A_wire [0:N-1][0:N];    // [row][col_tap]
    wire signed [DATA_WIDTH-1:0] B_wire [0:N][0:N-1];    // [row_tap][col]
    wire signed [ACC_WIDTH-1:0]  pe_result [0:N-1][0:N-1];

    // -------------------------------------------------------------------------
    // Connect flat edge inputs to the first tap of each routing array
    // -------------------------------------------------------------------------
    genvar ei;
    generate
        for (ei = 0; ei < N; ei = ei + 1) begin : gen_edge
            assign A_wire[ei][0] = A_in_flat[ei*DATA_WIDTH +: DATA_WIDTH];
            assign B_wire[0][ei] = B_in_flat[ei*DATA_WIDTH +: DATA_WIDTH];
        end
    endgenerate

    // -------------------------------------------------------------------------
    // NxN PE grid - nested generate loops
    // -------------------------------------------------------------------------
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

                    // A flows left → right
                    .A_in            (A_wire[gi][gj]),
                    .A_out           (A_wire[gi][gj+1]),

                    // B flows top → bottom
                    .B_in            (B_wire[gi][gj]),
                    .B_out           (B_wire[gi+1][gj]),

                    .partial_sum_in  ({ACC_WIDTH{1'b0}}),
                    .partial_sum_out (pe_result[gi][gj])
                );

            end
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Flatten 2D result to output bus
    // -------------------------------------------------------------------------
    genvar ri, rj;
    generate
        for (ri = 0; ri < N; ri = ri + 1) begin : gen_res_r
            for (rj = 0; rj < N; rj = rj + 1) begin : gen_res_c
                assign result_flat[(ri*N+rj)*ACC_WIDTH +: ACC_WIDTH] = pe_result[ri][rj];
            end
        end
    endgenerate

endmodule