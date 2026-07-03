// =============================================================================
// Module      : systolic_top
// Project     : 8x8 Systolic Array Matrix Multiplier
// Standard    : Verilog-2001
//
// Description:
//   Top-level module.  Instantiates all submodules and connects them.
//
// Block diagram:
//
//   A_data_in ──┐
//   start     ──┤
//               ▼
//          ┌──────────┐   wr_a    ┌──────────────┐
//          │          │──────────►│  matrix_a_buf │──row_out_flat──┐
//          │          │           └──────────────┘                 │
//          │Controller│   wr_b    ┌──────────────┐                 ▼
//          │  (FSM)   │──────────►│  matrix_b_buf │──col_out_flat──►  PE Array (8x8)
//          │          │           └──────────────┘                 │
//          │          │  pe_clk_en / pe_rst_n ────────────────────►│
//          └──────────┘                                            │result_flat
//               │                                                  ▼
//               │  capture_en          ┌──────────────────────────┐
//               └─────────────────────►│     output_buffer        │──►rd_data
//                                      └──────────────────────────┘
//
// Usage protocol:
//   1. Assert rst_n = 0 for at least 2 cycles, then release.
//   2. Present A_data_in = A[0][0]  on the same cycle start = 1.
//   3. Continue feeding A[0][1], A[0][2]... A[N-1][N-1] in row-major order
//      (N²-1 more elements after the first).
//   4. After A is loaded, the FSM automatically enters LOAD_B.
//      Present B_data_in = B[0][0] on the first LOAD_B cycle, and so on.
//   5. Wait for done = 1.
//   6. Read results: set rd_en=1, step rd_addr from 0 to N²-1.
//      rd_data is valid one cycle after rd_en.
//      rd_data[r*N+c] = C[r][c].
// =============================================================================

`timescale 1ns/1ps

module systolic_top #(
    parameter N          = 8,
    parameter DATA_WIDTH = 16,
    parameter ACC_WIDTH  = 40
)(
    input  wire                          clk,
    input  wire                          rst_n,
    input  wire                          start,

    // Serial element inputs (row-major order, one per clock)
    input  wire signed [DATA_WIDTH-1:0]  A_data_in,
    input  wire signed [DATA_WIDTH-1:0]  B_data_in,

    // Result readout
    input  wire                          rd_en,
    input  wire [$clog2(N*N)-1:0]        rd_addr,
    output wire signed [ACC_WIDTH-1:0]   rd_data,

    // Status / performance
    output wire                          done,
    output wire [31:0]                   total_cycles,
    output wire [31:0]                   compute_cycles,
    output wire [31:0]                   idle_cycles
);

    // =========================================================================
    // Internal control wires from controller
    // =========================================================================
    wire                   wr_en_a,  wr_en_b;
    wire [$clog2(N)-1:0]   wr_row_a, wr_col_a;
    wire [$clog2(N)-1:0]   wr_row_b, wr_col_b;
    wire                   pe_clk_en, pe_rst_n;
    wire                   rd_en_a,   rd_en_b;
    wire                   capture_en;

    // =========================================================================
    // Internal data wires
    // =========================================================================
    wire [N*DATA_WIDTH-1:0]  A_edge_flat;   // buffer A → PE left edge
    wire [N*DATA_WIDTH-1:0]  B_edge_flat;   // buffer B → PE top  edge
    wire [N*N*ACC_WIDTH-1:0] result_flat;   // PE array → output buffer

    wire capture_done_nc;   // not used externally

    // =========================================================================
    // Controller FSM
    // =========================================================================
    controller #(
        .N(N), .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_ctrl (
        .clk           (clk),
        .rst_n         (rst_n),
        .start         (start),
        .wr_en_a       (wr_en_a),
        .wr_row_a      (wr_row_a),
        .wr_col_a      (wr_col_a),
        .wr_en_b       (wr_en_b),
        .wr_row_b      (wr_row_b),
        .wr_col_b      (wr_col_b),
        .pe_clk_en     (pe_clk_en),
        .pe_rst_n      (pe_rst_n),
        .rd_en_a       (rd_en_a),
        .rd_en_b       (rd_en_b),
        .capture_en    (capture_en),
        .done          (done),
        .total_cycles  (total_cycles),
        .compute_cycles(compute_cycles),
        .idle_cycles   (idle_cycles)
    );

    // =========================================================================
    // Matrix A buffer
    // =========================================================================
    matrix_a_buffer #(
        .N(N), .DATA_WIDTH(DATA_WIDTH)
    ) u_buf_a (
        .clk          (clk),
        .rst_n        (rst_n),
        .wr_en        (wr_en_a),
        .wr_row       (wr_row_a),
        .wr_col       (wr_col_a),
        .wr_data      (A_data_in),
        .rd_en        (rd_en_a),
        .row_out_flat (A_edge_flat),
        .rd_col       ()
    );

    // =========================================================================
    // Matrix B buffer
    // =========================================================================
    matrix_b_buffer #(
        .N(N), .DATA_WIDTH(DATA_WIDTH)
    ) u_buf_b (
        .clk          (clk),
        .rst_n        (rst_n),
        .wr_en        (wr_en_b),
        .wr_row       (wr_row_b),
        .wr_col       (wr_col_b),
        .wr_data      (B_data_in),
        .rd_en        (rd_en_b),
        .col_out_flat (B_edge_flat),
        .rd_row       ()
    );

    // =========================================================================
    // 8×8 PE Array
    // pe_rst_n is driven by the controller (asserted in INIT state only)
    // =========================================================================
    pe_array #(
        .N(N), .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_pe_array (
        .clk         (clk),
        .rst_n       (pe_rst_n),     // FSM-controlled PE reset
        .clk_en      (pe_clk_en),
        .A_in_flat   (A_edge_flat),
        .B_in_flat   (B_edge_flat),
        .result_flat (result_flat)
    );

    // =========================================================================
    // Output buffer
    // =========================================================================
    output_buffer #(
        .N(N), .ACC_WIDTH(ACC_WIDTH)
    ) u_outbuf (
        .clk          (clk),
        .rst_n        (rst_n),
        .capture_en   (capture_en),
        .data_in_flat (result_flat),
        .rd_en        (rd_en),
        .rd_addr      (rd_addr),
        .rd_data      (rd_data),
        .capture_done (capture_done_nc)
    );

endmodule