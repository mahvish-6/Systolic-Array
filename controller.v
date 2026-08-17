`timescale 1ns/1ps

module controller #(
    parameter N          = 8,
    parameter DATA_WIDTH = 16,
    parameter ACC_WIDTH  = 40
)(
    input  wire clk,
    input  wire rst_n,
    input  wire start,

    output reg                    wr_en_a,
    output reg  [$clog2(N)-1:0]   wr_row_a,
    output reg  [$clog2(N)-1:0]   wr_col_a,

    output reg                    wr_en_b,
    output reg  [$clog2(N)-1:0]   wr_row_b,
    output reg  [$clog2(N)-1:0]   wr_col_b,

    output reg                    pe_clk_en,
    output reg                    pe_rst_n,

    output reg                    rd_en_a,
    output reg                    rd_en_b,

    output reg                    capture_en,

    output reg                    done,

    output reg [31:0]             total_cycles,
    output reg [31:0]             compute_cycles,
    output reg [31:0]             idle_cycles
);

    localparam [2:0]
        ST_IDLE    = 3'd0,
        ST_LOAD_A  = 3'd1,
        ST_LOAD_B  = 3'd2,
        ST_INIT     = 3'd3,
        ST_COMPUTE = 3'd4,
        ST_STORE   = 3'd5,
        ST_DONE    = 3'd6;

    localparam TOTAL_ELEMS = N * N;
    localparam COMPUTE_CYCLES = 3*N + 2;

    reg [2:0]                         state;
    reg [$clog2(TOTAL_ELEMS+1)-1:0]  elem_cnt;
    reg [$clog2(COMPUTE_CYCLES+1)-1:0] comp_cnt;

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= ST_IDLE;
        end
        else begin
            case (state)
                ST_IDLE:
                    if (start)
                        state <= ST_LOAD_A;

                ST_LOAD_A:
                    if (elem_cnt == TOTAL_ELEMS - 1)
                        state <= ST_LOAD_B;

                ST_LOAD_B:
                    if (elem_cnt == TOTAL_ELEMS - 1)
                        state <= ST_INIT;

                ST_INIT:
                    state <= ST_COMPUTE;

                ST_COMPUTE:
                    if (comp_cnt == COMPUTE_CYCLES - 1)
                        state <= ST_STORE;

                ST_STORE:
                    state <= ST_DONE;

                ST_DONE:
                    state <= ST_IDLE;

                default:
                    state <= ST_IDLE;
            endcase
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            elem_cnt <= 0;
        end
        else begin
            case (state)
                ST_LOAD_A,
                ST_LOAD_B: begin
                    if (elem_cnt == TOTAL_ELEMS - 1)
                        elem_cnt <= 0;
                    else
                        elem_cnt <= elem_cnt + 1;
                end

                default:
                    elem_cnt <= 0;
            endcase
        end
    end

    always @(posedge clk) begin
        if (!rst_n)
            comp_cnt <= 0;
        else if (state == ST_COMPUTE)
            comp_cnt <= comp_cnt + 1;
        else
            comp_cnt <= 0;
    end

    always @(*) begin
        wr_en_a    = 1'b0;
        wr_row_a   = {$clog2(N){1'b0}};
        wr_col_a   = {$clog2(N){1'b0}};

        wr_en_b    = 1'b0;
        wr_row_b   = {$clog2(N){1'b0}};
        wr_col_b   = {$clog2(N){1'b0}};

        pe_clk_en  = 1'b0;
        pe_rst_n   = 1'b1;

        rd_en_a    = 1'b0;
        rd_en_b    = 1'b0;

        capture_en = 1'b0;
        done       = 1'b0;

        case (state)
            ST_IDLE: begin
            end

            ST_LOAD_A: begin
                wr_en_a  = 1'b1;
                wr_row_a = elem_cnt / N;
                wr_col_a = elem_cnt % N;
            end

            ST_LOAD_B: begin
                wr_en_b  = 1'b1;
                wr_row_b = elem_cnt / N;
                wr_col_b = elem_cnt % N;
            end

            ST_INIT: begin
                pe_rst_n = 1'b0;
            end

            ST_COMPUTE: begin
                pe_clk_en = 1'b1;
                rd_en_a   = 1'b1;
                rd_en_b   = 1'b1;
            end

            ST_STORE: begin
                capture_en = 1'b1;
            end

            ST_DONE: begin
                done = 1'b1;
            end
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            total_cycles   <= 0;
            compute_cycles <= 0;
            idle_cycles    <= 0;
        end
        else begin
            if (state != ST_IDLE && state != ST_DONE)
                total_cycles <= total_cycles + 1;

            if (state == ST_COMPUTE)
                compute_cycles <= compute_cycles + 1;

            if (state == ST_IDLE)
                idle_cycles <= idle_cycles + 1;
        end
    end

endmodule
