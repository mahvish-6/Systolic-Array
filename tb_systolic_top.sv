`timescale 1ns/1ps

module tb_systolic_top;

    localparam int N          = 8;
    localparam int DATA_WIDTH = 16;
    localparam int ACC_WIDTH  = 40;
    localparam int CLK_PERIOD = 10;

    typedef logic signed [DATA_WIDTH-1:0] data_t;
    typedef data_t                        matrix_t [N][N];
    typedef logic signed [ACC_WIDTH-1:0]  acc_t;
    typedef acc_t                         acc_matrix_t [N][N];

    logic                    clk;
    logic                    rst_n;
    logic                    start;
    data_t                   A_data_in;
    data_t                   B_data_in;
    logic                    rd_en;
    logic [$clog2(N*N)-1:0]  rd_addr;
    acc_t                    rd_data;
    logic                    done;
    logic [31:0]             total_cycles, compute_cycles, idle_cycles;

    int errors    = 0;
    int tests_run = 0;

    systolic_top #(
        .N          (N),
        .DATA_WIDTH (DATA_WIDTH),
        .ACC_WIDTH  (ACC_WIDTH)
    ) dut (
        .clk            (clk),
        .rst_n          (rst_n),
        .start          (start),
        .A_data_in      (A_data_in),
        .B_data_in      (B_data_in),
        .rd_en          (rd_en),
        .rd_addr        (rd_addr),
        .rd_data        (rd_data),
        .done           (done),
        .total_cycles   (total_cycles),
        .compute_cycles (compute_cycles),
        .idle_cycles    (idle_cycles)
    );

    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    task automatic reset_dut();
        rst_n     = 1'b0;
        start     = 1'b0;
        A_data_in = '0;
        B_data_in = '0;
        rd_en     = 1'b0;
        rd_addr   = '0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
    endtask

    task automatic load_matrices(input matrix_t mat_a, input matrix_t mat_b);
        start <= 1'b1;
        @(posedge clk);
        start <= 1'b0;

        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                A_data_in <= mat_a[i][j];
                @(posedge clk);
            end
        end

        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                B_data_in <= mat_b[i][j];
                @(posedge clk);
            end
        end
    endtask

    task automatic wait_for_done();
        int timeout = 0;
        while (!done) begin
            @(posedge clk);
            timeout++;
            if (timeout > 10000) begin
                $error("TIMEOUT: done never asserted");
                $finish;
            end
        end
        @(posedge clk);
    endtask

    task automatic read_result(input int r, input int c, output acc_t val);
        rd_addr <= r * N + c;
        rd_en   <= 1'b1;
        @(posedge clk);
        rd_en   <= 1'b0;
        val = rd_data;
        @(posedge clk);
    endtask

    function automatic acc_matrix_t golden_multiply(input matrix_t a, input matrix_t b);
        acc_matrix_t result;
        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                longint sum = 0;
                for (int k = 0; k < N; k++)
                    sum += longint'(a[i][k]) * longint'(b[k][j]);
                result[i][j] = acc_t'(sum);
            end
        end
        return result;
    endfunction

    task automatic run_test(input string test_name, input matrix_t mat_a, input matrix_t mat_b);
        acc_matrix_t golden;
        acc_t        got;
        int          local_errors = 0;

        tests_run++;
        $display("\n=== TEST: %s ===", test_name);

        golden = golden_multiply(mat_a, mat_b);

        reset_dut();
        load_matrices(mat_a, mat_b);
        wait_for_done();

        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                read_result(i, j, got);
                if (got !== golden[i][j]) begin
                    $display("  MISMATCH C[%0d][%0d]: got=%0d expected=%0d",
                              i, j, got, golden[i][j]);
                    local_errors++;
                end
            end
        end

        if (local_errors == 0)
            $display("  PASS - all %0d elements correct  (total_cycles=%0d, compute_cycles=%0d, idle_cycles=%0d)",
                      N*N, total_cycles, compute_cycles, idle_cycles);
        else begin
            $display("  FAIL - %0d/%0d elements wrong", local_errors, N*N);
            errors += local_errors;
        end
    endtask

    function automatic matrix_t random_matrix(input int max_abs);
        matrix_t m;
        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++)
                m[i][j] = data_t'($urandom_range(0, 2*max_abs) - max_abs);
        return m;
    endfunction

    initial begin
        matrix_t A, B;

        $srandom(1);
        $display("Starting systolic_top testbench, N=%0d, DATA_WIDTH=%0d, ACC_WIDTH=%0d",
                  N, DATA_WIDTH, ACC_WIDTH);

        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++)
                A[i][j] = (i == j) ? data_t'(1) : data_t'(0);
        B = random_matrix(20);
        run_test("Identity x Random", A, B);

        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                A[i][j] = '0;
                B[i][j] = '0;
            end
        run_test("Zero x Zero", A, B);

        for (int i = 0; i < N; i++)
            for (int j = 0; j < N; j++) begin
                A[i][j] = data_t'(1);
                B[i][j] = data_t'(1);
            end
        run_test("Ones x Ones", A, B);

        for (int t = 0; t < 3; t++) begin
            A = random_matrix(50);
            B = random_matrix(50);
            run_test($sformatf("Random (small) #%0d", t + 1), A, B);
        end

        A = random_matrix(200);
        B = random_matrix(200);
        run_test("Random (mixed sign, larger)", A, B);

        for (int i = 0; i < N; i++) begin
            for (int j = 0; j < N; j++) begin
                A[i][j] = ((i + j) % 2) ? data_t'(-32768) : data_t'(32767);
                B[i][j] = ((i + j) % 2) ? data_t'(32767)  : data_t'(-32768);
            end
        end
        run_test("Max-magnitude alternating", A, B);

        $display("\n====================================");
        if (errors == 0)
            $display("ALL %0d TESTS PASSED", tests_run);
        else
            $display("%0d TOTAL MISMATCHES across %0d tests", errors, tests_run);
        $display("====================================");

        $finish;
    end

    initial begin
        $dumpfile("tb_systolic_top.vcd");
        $dumpvars(0, tb_systolic_top);
    end

endmodule
