// =============================================================================
// Testbench  : tb_systolic_top
// DUT        : systolic_top
// Language   : SystemVerilog (verification only; RTL stays Verilog-2001)
//
// Architecture:
//   Driver    → feeds matrices to DUT serial interface
//   Monitor   → captures DUT results after done=1
//   Scoreboard→ computes C=A*B in software and compares with DUT
//
// Critical loading protocol (matches controller.v LOAD_A timing):
//   The FSM enters LOAD_A on the cycle AFTER start is sampled.
//   In LOAD_A cycle 0, elem_cnt=0 → writes A_data_in to mem[0][0].
//   Therefore A_data_in must already be A[0][0] on the clock edge where
//   start=1 is registered. The driver does this by asserting both
//   start=1 and A_data_in=A[0][0] before the same posedge.
//
// Compute timing (N=8):
//   INIT clears PEs (1 cycle).
//   COMPUTE asserts rd_en for COMPUTE_CYCLES = 2*N+4 = 20 cycles.
//   PE[7][7] finishes on COMPUTE cycle 16 (worst case).
//   Remaining 4 cycles are drain margin.
//   STORE captures all 64 values atomically on the next cycle.
//
// 10 test cases:
//    1. Identity A × random B         → result equals B
//    2. Zero A × random B             → result all zeros
//    3. Random small positive (1-50)
//    4. Negative A, positive B
//    5. Both negative (neg×neg = pos)
//    6. Uniform matrix 100×100×8=80000
//    7. INT16_MAX stress
//    8. Mixed-sign checkerboard
//    9. Constrained random (-128 to 127)
//   10. Constrained random (different seed)
// =============================================================================

`timescale 1ns/1ps

module tb_systolic_top;

    // =========================================================================
    // Parameters
    // =========================================================================
    localparam int N          = 8;
    localparam int DATA_WIDTH = 16;
    localparam int ACC_WIDTH  = 40;
    localparam int CLK_HALF   = 5;   // 10 ns period

    // =========================================================================
    // Clock and primary DUT signals
    // =========================================================================
    logic                          clk = 0;
    logic                          rst_n;
    logic                          start;
    logic signed [DATA_WIDTH-1:0]  A_data_in;
    logic signed [DATA_WIDTH-1:0]  B_data_in;
    logic                          rd_en;
    logic [$clog2(N*N)-1:0]        rd_addr;
    logic signed [ACC_WIDTH-1:0]   rd_data;
    logic                          done;
    logic [31:0]                   total_cycles;
    logic [31:0]                   compute_cycles;
    logic [31:0]                   idle_cycles;

    always #CLK_HALF clk = ~clk;

    // =========================================================================
    // DUT
    // =========================================================================
    systolic_top #(
        .N(N), .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) dut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .A_data_in(A_data_in), .B_data_in(B_data_in),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data),
        .done(done),
        .total_cycles(total_cycles), .compute_cycles(compute_cycles),
        .idle_cycles(idle_cycles)
    );

    // =========================================================================
    // Shared test data - set by each test task before calling run_test
    // =========================================================================
    logic signed [DATA_WIDTH-1:0] mat_A [N][N];
    logic signed [DATA_WIDTH-1:0] mat_B [N][N];
    logic signed [ACC_WIDTH-1:0]  expected [N][N];
    logic signed [ACC_WIDTH-1:0]  captured [N][N];

    int pass_count;
    int fail_count;

    // =========================================================================
    // Reference model (pure software, no hardware timing involved)
    // IMPORTANT: zeros expected before accumulating to prevent cross-test bleed
    // =========================================================================
    task automatic compute_reference();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                expected[i][j] = '0;                     // ← must zero first
                for (int k = 0; k < N; k++)
                    expected[i][j] += $signed(mat_A[i][k]) * $signed(mat_B[k][j]);
            end
    endtask

    // =========================================================================
    // Driver
    //   The FSM controller writes A_data_in to mem[0][0] on the FIRST LOAD_A
    //   cycle, which is the cycle immediately after start is sampled.
    //   Therefore: drive A_data_in = A[0][0] on the SAME posedge as start=1.
    //
    //   Sequence:
    //     Cycle T:   start=1, A_data_in=A[0][0]          (IDLE→LOAD_A, writes [0][0])
    //     Cycle T+1: start=0, A_data_in=A[0][1]          (LOAD_A, writes [0][1])
    //     ...
    //     Cycle T+N²-1: A_data_in=A[N-1][N-1]           (LOAD_A, writes [N-1][N-1])
    //     Cycle T+N²:   FSM→LOAD_B, B_data_in=B[0][0]   (writes [0][0])
    //     ...
    //     Cycle T+2N²-1: B_data_in=B[N-1][N-1]          (writes [N-1][N-1])
    //     FSM auto-advances to INIT → COMPUTE → STORE → DONE
    // =========================================================================
    task automatic driver_run();
        int idx;

        // Present A[0][0] with start pulse
        @(posedge clk);
        start     <= 1;
        A_data_in <= mat_A[0][0];
        B_data_in <= '0;

        // Remaining A elements (indices 1 .. N²-1)
        for (idx = 1; idx < N*N; idx++) begin
            @(posedge clk);
            start     <= 0;
            A_data_in <= mat_A[idx / N][idx % N];
        end

        // First B element (FSM transitions to LOAD_B automatically)
        @(posedge clk);
        start     <= 0;
        A_data_in <= '0;
        B_data_in <= mat_B[0][0];

        // Remaining B elements (indices 1 .. N²-1)
        for (idx = 1; idx < N*N; idx++) begin
            @(posedge clk);
            B_data_in <= mat_B[idx / N][idx % N];
        end

        // Clear data lines; FSM continues to INIT/COMPUTE/STORE/DONE
        @(posedge clk);
        A_data_in <= '0;
        B_data_in <= '0;
    endtask

    // =========================================================================
    // Monitor: wait for done=1, then read back all N*N results
    //   rd_data is valid one cycle after rd_en (synchronous read).
    // =========================================================================
    task automatic monitor_run();
        wait (done === 1'b1);
        repeat(3) @(posedge clk);   // let output buffer stabilise after capture

        for (int r = 0; r < N; r++) begin
            for (int c = 0; c < N; c++) begin
                @(posedge clk);
                rd_en   <= 1;
                rd_addr <= r * N + c;
                @(posedge clk);     // data appears one cycle after rd_en
                #1;
                captured[r][c] = rd_data;
            end
        end
        @(posedge clk);
        rd_en <= 0;
    endtask

    // =========================================================================
    // Scoreboard: compare DUT outputs to reference model
    // =========================================================================
    task automatic scoreboard_check(input string test_name);
        bit pass;
        pass = 1;

        $display("\n--- %s ---", test_name);
        for (int r = 0; r < N; r++)
            for (int c = 0; c < N; c++)
                if (captured[r][c] !== expected[r][c]) begin
                    $display("  MISMATCH C[%0d][%0d]: DUT=%0d  REF=%0d",
                              r, c,
                              $signed(captured[r][c]),
                              $signed(expected[r][c]));
                    pass = 0;
                end

        if (pass) begin
            $display("  PASS: all 64 results correct");
            pass_count++;
        end else begin
            $display("  FAIL: output mismatch detected");
            fail_count++;
        end

        $display("  Perf - total:%0d  compute:%0d  idle:%0d  cycles",
                  total_cycles, compute_cycles, idle_cycles);
    endtask

    // =========================================================================
    // Top-level test runner: reference model + fork driver/monitor + scoreboard
    // =========================================================================
    task automatic run_test(input string name);
        compute_reference();
        fork
            driver_run();
            monitor_run();
        join
        scoreboard_check(name);
        repeat(5) @(posedge clk);   // inter-test gap
    endtask

    // =========================================================================
    // Individual test setup tasks
    // =========================================================================

    task automatic test_identity();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = (i == j) ? 16'sd1 : 16'sd0;
                mat_B[i][j] = $urandom_range(1, 100);
            end
        run_test("Test01: Identity_A × Random_B  (result == B)");
    endtask

    task automatic test_zero_a();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = 16'sd0;
                mat_B[i][j] = $urandom_range(1, 200);
            end
        run_test("Test02: Zero_A × Random_B  (result all zeros)");
    endtask

    task automatic test_random_positive();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = $urandom_range(1, 50);
                mat_B[i][j] = $urandom_range(1, 50);
            end
        run_test("Test03: Random small positive (1-50)");
    endtask

    task automatic test_negative_a();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = -$signed($urandom_range(1, 30));
                mat_B[i][j] =  $urandom_range(1, 30);
            end
        run_test("Test04: Negative_A × Positive_B");
    endtask

    task automatic test_both_negative();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = -$signed($urandom_range(1, 20));
                mat_B[i][j] = -$signed($urandom_range(1, 20));
            end
        run_test("Test05: Both_Negative (neg*neg = pos)");
    endtask

    task automatic test_uniform_100();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = 16'sd100;
                mat_B[i][j] = 16'sd100;
                // Each C[i][j] = 100*100*8 = 80,000
            end
        run_test("Test06: Uniform 100×100  (C[i][j]=80000)");
    endtask

    task automatic test_int16_max();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = 16'sd32767;   // INT16_MAX
                mat_B[i][j] = 16'sd32767;
                // C[i][j] = 32767*32767*8 = 8,589,410,312 - fits in 40-bit signed
            end
        run_test("Test07: INT16_MAX stress  (C[i][j]=8589410312)");
    endtask

    task automatic test_mixed_signs();
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = ((i+j) % 2 == 0)
                              ?  $urandom_range(1, 30)
                              : -$signed($urandom_range(1, 30));
                mat_B[i][j] = (j % 2 == 0)
                              ?  $urandom_range(1, 30)
                              : -$signed($urandom_range(1, 30));
            end
        run_test("Test08: Mixed-sign checkerboard");
    endtask

    task automatic test_constrained_random(input string name);
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                mat_A[i][j] = signed'($urandom_range(0, 255)) - 128;  // -128..127
                mat_B[i][j] = signed'($urandom_range(0, 255)) - 128;
            end
        run_test(name);
    endtask

    // =========================================================================
    // Main stimulus
    // =========================================================================
    initial begin
        $dumpfile("sim/systolic_top_wave.vcd");
        $dumpvars(0, tb_systolic_top);

        pass_count = 0;
        fail_count = 0;

        // Initialise DUT inputs
        rst_n     = 0;
        start     = 0;
        A_data_in = '0;
        B_data_in = '0;
        rd_en     = 0;
        rd_addr   = '0;

        // Apply reset
        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(3) @(posedge clk);

        $display("\n========================================");
        $display("  8×8 Systolic Array - Full Verification");
        $display("  N=%0d  DATA=%0d-bit  ACC=%0d-bit", N, DATA_WIDTH, ACC_WIDTH);
        $display("========================================");

        test_identity();
        test_zero_a();
        test_random_positive();
        test_negative_a();
        test_both_negative();
        test_uniform_100();
        test_int16_max();
        test_mixed_signs();
        test_constrained_random("Test09: Constrained random (-128 to 127)");
        test_constrained_random("Test10: Constrained random (second seed)");

        // Final report
        $display("\n========================================");
        $display("  FINAL VERIFICATION REPORT");
        $display("  Tests PASSED : %0d / 10", pass_count);
        $display("  Tests FAILED : %0d / 10", fail_count);
        $display("========================================");
        if (fail_count == 0)
            $display("  >>> ALL 10 TESTS PASSED - DESIGN CORRECT <<<");
        else
            $display("  >>> %0d FAILURE(S) DETECTED <<<", fail_count);

        $finish;
    end

    // Watchdog
    initial begin
        #5_000_000;
        $display("TIMEOUT: simulation exceeded 5 ms limit");
        $finish;
    end

endmodule