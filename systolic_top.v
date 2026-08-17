`timescale 1ns/1ps

module systolic_top #(
    parameter N          = 8,
    parameter DATA_WIDTH = 16,
    parameter ACC_WIDTH  = 40
)(
    input  wire                          clk,
    input  wire                          rst_n,
    input  wire                          start,

    input  wire signed [DATA_WIDTH-1:0] A_data_in,
    input  wire signed [DATA_WIDTH-1:0] B_data_in,

    input  wire                          rd_en,
    input  wire [$clog2(N*N)-1:0]        rd_addr,
    output wire signed [ACC_WIDTH-1:0]   rd_data,

    output wire                          done,
    output wire [31:0]                   total_cycles,
    output wire [31:0]                   compute_cycles,
    output wire [31:0]                   idle_cycles
);

    wire                   wr_en_a, wr_en_b;
    wire [$clog2(N)-1:0]   wr_row_a, wr_col_a;
    wire [$clog2(N)-1:0]   wr_row_b, wr_col_b;
    wire                   pe_clk_en, pe_rst_n;
    wire                   rd_en_a, rd_en_b;
    wire                   capture_en;

    wire [N*DATA_WIDTH-1:0]      A_edge_flat;
    wire [N*DATA_WIDTH-1:0]      B_edge_flat;
    wire [N*N*ACC_WIDTH-1:0]    result_flat;

    wire capture_done_nc;

    controller #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) u_ctrl (
        .clk            (clk),
        .rst_n          (rst_n),
        .start          (start),
        .wr_en_a        (wr_en_a),
        .wr_row_a       (wr_row_a),
        .wr_col_a       (wr_col_a),
        .wr_en_b        (wr_en_b),
        .wr_row_b       (wr_row_b),
        .wr_col_b       (wr_col_b),
        .pe_clk_en      (pe_clk_en),
        .pe_rst_n       (pe_rst_n),
        .rd_en_a        (rd_en_a),
        .rd_en_b        (rd_en_b),
        .capture_en     (capture_en),
        .done           (done),
        .total_cycles   (total_cycles),
        .compute_cycles (compute_cycles),
        .idle_cycles    (idle_cycles)
    );

    matrix_a_buffer #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH)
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

    matrix_b_buffer #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH)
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

    pe_array #(
        .N(N),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) u_pe_array (
        .clk         (clk),
        .rst_n       (pe_rst_n),
        .clk_en      (pe_clk_en),
        .A_in_flat   (A_edge_flat),
        .B_in_flat   (B_edge_flat),
        .result_flat (result_flat)
    );

    output_buffer #(
        .N(N),
        .ACC_WIDTH(ACC_WIDTH)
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
