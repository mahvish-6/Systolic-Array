`timescale 1ns/1ps

module output_buffer #(
    parameter N = 8,
    parameter ACC_WIDTH = 40
)(
    input wire clk,
    input wire rst_n,

    input wire capture_en,
    input wire [N*N*ACC_WIDTH-1:0] data_in_flat,

    input wire rd_en,
    input wire [$clog2(N*N)-1:0] rd_addr,
    output reg signed [ACC_WIDTH-1:0] rd_data,

    output reg capture_done
);

    reg signed [ACC_WIDTH-1:0] mem [0:N*N-1];

    integer idx;

    always @(posedge clk) begin
        if (!rst_n) begin
            capture_done <= 1'b0;

            for (idx = 0; idx < N*N; idx = idx + 1)
                mem[idx] <= {ACC_WIDTH{1'b0}};
        end
        else begin
            capture_done <= 1'b0;

            if (capture_en) begin
                for (idx = 0; idx < N*N; idx = idx + 1)
                    mem[idx] <= data_in_flat[(idx*ACC_WIDTH-1 +: ACC_WIDTH];

                capture_done <= 1'b1;
            end
        end
    end

    always @(posedge clk) begin
        if (!rst_n)
            rd_data <= {ACC_WIDTH{1'b0}};
        else if (rd_en)
            rd_data <= mem[rd_addr];
    end

endmodule
