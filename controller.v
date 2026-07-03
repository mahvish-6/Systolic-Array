// =============================================================================
// Module      : controller
// Project     : 8x8 Systolic Array Matrix Multiplier
// Standard    : Verilog-2001
//
// Description:
//   Moore FSM that sequences the entire matrix-multiplication operation.
//
// State diagram:
//
//   IDLE ──(start)──► LOAD_A ──(N²)──► LOAD_B ──(N²)──► INIT ──► COMPUTE ──(done_cnt)──► STORE ──► DONE
//    ▲                                                                                                  │
//    └──────────────────────────────────────────────────────────────────────────────────────────────────┘
//
// State descriptions:
//   IDLE     : Waiting for start pulse. All enables deasserted.
//   LOAD_A   : Receives N² serial elements into matrix_a_buffer.
//              wr_en_a is asserted; wr_row/col decoded from elem_cnt.
//              The FIRST element (A[0][0]) must already be on A_data_in
//              when start is sampled (driver presents data with the start pulse).
//   LOAD_B   : Same process for matrix_b_buffer. Transitions automatically
//              after N² cycles.
//   INIT     : Holds pe_rst_n LOW for one cycle, clearing all PE accumulators.
//              Also clears buffer rd counters via the buffers' own reset logic.
//   COMPUTE  : Asserts pe_clk_en + rd_en_a + rd_en_b for COMPUTE_CYCLES cycles.
//              Data flows through the PE array; accumulators fill up.
//              COMPUTE_CYCLES = 2N+4 gives the full 2N-1 pipeline fill plus
//              additional drain margin.
//   STORE    : Asserts capture_en for one cycle to latch all PE results.
//   DONE     : Asserts done for one cycle. Returns to IDLE next cycle.
//
// LOADING PROTOCOL (critical timing note):
//   The controller writes elem_cnt=0 on the FIRST cycle in LOAD_A.
//   Therefore the testbench/driver MUST present A_data_in = A[0][0]
//   on the same clock edge that start=1 is sampled - NOT one cycle later.
//   Concretely: drive A_data_in = A[0][0] before the posedge where start=1
//   is registered by the FSM.
//
// Parameterisation:
//   Changing N resizes the element counter, compute counter, and all timing
//   automatically. No manual changes to logic needed.
// =============================================================================

`timescale 1ns/1ps

module controller #(
    parameter N          = 8,
    parameter DATA_WIDTH = 16,
    parameter ACC_WIDTH  = 40
)(
    input  wire  clk,
    input  wire  rst_n,
    input  wire  start,

    // Matrix A buffer write control
    output reg                    wr_en_a,
    output reg  [$clog2(N)-1:0]   wr_row_a,
    output reg  [$clog2(N)-1:0]   wr_col_a,

    // Matrix B buffer write control
    output reg                    wr_en_b,
    output reg  [$clog2(N)-1:0]   wr_row_b,
    output reg  [$clog2(N)-1:0]   wr_col_b,

    // PE array control
    output reg                    pe_clk_en,  // enables all PE registers
    output reg                    pe_rst_n,   // active-low reset for PE array

    // Buffer read enables
    output reg                    rd_en_a,
    output reg                    rd_en_b,

    // Output buffer
    output reg                    capture_en,

    // Status
    output reg                    done,

    // Performance counters
    output reg [31:0]             total_cycles,
    output reg [31:0]             compute_cycles,
    output reg [31:0]             idle_cycles
);

    // =========================================================================
    // State encoding
    // =========================================================================
    localparam [2:0]
        ST_IDLE    = 3'd0,
        ST_LOAD_A  = 3'd1,
        ST_LOAD_B  = 3'd2,
        ST_INIT    = 3'd3,
        ST_COMPUTE = 3'd4,
        ST_STORE   = 3'd5,
        ST_DONE    = 3'd6;

    // Number of elements in one matrix
    localparam TOTAL_ELEMS = N * N;

    // Compute phase duration:
    //   Last accumulation at PE[N-1][N-1] occurs on COMPUTE cycle (N-1)+N+1 = 2N
    //   We add 4 extra cycles for drain margin → 2N+4.
    localparam COMPUTE_CYCLES = 2*N + 4;

    // =========================================================================
    // State and counters
    // =========================================================================
    reg [2:0]                         state;
    reg [$clog2(TOTAL_ELEMS+1)-1:0]  elem_cnt;   // counts elements loaded 0..N²-1
    reg [$clog2(COMPUTE_CYCLES+1)-1:0] comp_cnt; // counts compute cycles

    // =========================================================================
    // State transitions (sequential)
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            state <= ST_IDLE;
        end else begin
            case (state)
                ST_IDLE    : if (start)
                                 state <= ST_LOAD_A;

                ST_LOAD_A  : if (elem_cnt == TOTAL_ELEMS - 1)
                                 state <= ST_LOAD_B;

                ST_LOAD_B  : if (elem_cnt == TOTAL_ELEMS - 1)
                                 state <= ST_INIT;

                ST_INIT    :     state <= ST_COMPUTE;

                ST_COMPUTE : if (comp_cnt == COMPUTE_CYCLES - 1)
                                 state <= ST_STORE;

                ST_STORE   :     state <= ST_DONE;

                ST_DONE    :     state <= ST_IDLE;

                default    :     state <= ST_IDLE;
            endcase
        end
    end

    // =========================================================================
    // Element counter - shared between LOAD_A and LOAD_B
    // Reset to 0 at the start of each LOAD phase and when leaving it.
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            elem_cnt <= 0;
        end else begin
            case (state)
                ST_LOAD_A,
                ST_LOAD_B : begin
                    if (elem_cnt == TOTAL_ELEMS - 1)
                        elem_cnt <= 0;
                    else
                        elem_cnt <= elem_cnt + 1;
                end
                default   : elem_cnt <= 0;
            endcase
        end
    end

    // =========================================================================
    // Compute cycle counter
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n)
            comp_cnt <= 0;
        else if (state == ST_COMPUTE)
            comp_cnt <= comp_cnt + 1;
        else
            comp_cnt <= 0;
    end

    // =========================================================================
    // Output logic (registered Moore outputs - glitch-free)
    // All outputs default to safe values; only the active state overrides.
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            wr_en_a    <= 0;  wr_row_a <= 0;  wr_col_a <= 0;
            wr_en_b    <= 0;  wr_row_b <= 0;  wr_col_b <= 0;
            pe_clk_en  <= 0;
            pe_rst_n   <= 1;  // NOT in reset by default
            rd_en_a    <= 0;
            rd_en_b    <= 0;
            capture_en <= 0;
            done       <= 0;
        end else begin
            // Safe defaults every cycle
            wr_en_a    <= 0;
            wr_en_b    <= 0;
            pe_clk_en  <= 0;
            pe_rst_n   <= 1;
            rd_en_a    <= 0;
            rd_en_b    <= 0;
            capture_en <= 0;
            done       <= 0;

            case (state)
                ST_IDLE : ; // all idle

                ST_LOAD_A : begin
                    wr_en_a  <= 1;
                    // Decode flat element counter to row/col (row-major)
                    wr_row_a <= elem_cnt / N;   // synthesis uses a divider or shift
                    wr_col_a <= elem_cnt % N;   // for power-of-2 N these are just bit slices
                end

                ST_LOAD_B : begin
                    wr_en_b  <= 1;
                    wr_row_b <= elem_cnt / N;
                    wr_col_b <= elem_cnt % N;
                end

                ST_INIT : begin
                    // Reset PE accumulators for one cycle before computing.
                    // Buffer rd counters also reset because rd_en_a/b = 0 here.
                    pe_rst_n <= 0;
                end

                ST_COMPUTE : begin
                    pe_clk_en <= 1;
                    rd_en_a   <= 1;
                    rd_en_b   <= 1;
                end

                ST_STORE : begin
                    capture_en <= 1;
                end

                ST_DONE : begin
                    done <= 1;
                end
            endcase
        end
    end

    // =========================================================================
    // Performance counters
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            total_cycles   <= 0;
            compute_cycles <= 0;
            idle_cycles    <= 0;
        end else begin
            // Count every cycle that is not IDLE or DONE
            if (state != ST_IDLE && state != ST_DONE)
                total_cycles <= total_cycles + 1;

            if (state == ST_COMPUTE)
                compute_cycles <= compute_cycles + 1;

            if (state == ST_IDLE)
                idle_cycles <= idle_cycles + 1;
        end
    end

endmodule