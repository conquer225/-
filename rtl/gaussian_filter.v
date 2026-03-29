// ============================================================
// gaussian_filter.v
// 3x3 Gaussian filter, line-buffer + sliding-window architecture
// Kernel (fixed-point, divide by 16):
//   1  2  1
//   2  4  2
//   1  2  1
//
// Insertion point: vga_ctrl output --> gaussian_filter --> osd_box
// Clock domain   : clk_74m (74 MHz), RGB888
// Resolution     : 1280x720
// Pipeline latency: 3 clock cycles
// Block RAM usage : 3 line-buffers x 3 channels = 9 x (1280x8b) ~ 9 M9K
// ============================================================
`timescale 1ns/1ns
module gaussian_filter
(
    input             clk,        // clk_74m
    input             rst_n,      // active-low reset

    // --- Input from vga_ctrl ---
    input             valid_in,
    input  [11:0]     pix_x_in,
    input  [11:0]     pix_y_in,
    input  [7:0]      r_in,
    input  [7:0]      g_in,
    input  [7:0]      b_in,

    // --- Output to osd_box (latency = 3 cycles) ---
    output            valid_out,
    output [11:0]     pix_x_out,
    output [11:0]     pix_y_out,
    output [7:0]      r_out,
    output [7:0]      g_out,
    output [7:0]      b_out
);

// ------------------------------------------------------------
// Parameters
// ------------------------------------------------------------
parameter H_PIX = 12'd1280;

// ------------------------------------------------------------
// Line buffers  lb_X[buf_idx][pixel_addr]
// Quartus infers these as M9K block RAMs (synchronous read,
// 1-cycle latency).
// ------------------------------------------------------------
// *** NEW: line buffers ***
reg [7:0] lb_r [0:2][0:1279];
reg [7:0] lb_g [0:2][0:1279];
reg [7:0] lb_b [0:2][0:1279];

// ------------------------------------------------------------
// Write-pointer: which buffer receives the current row
// Increments at the start of each valid row (pix_x_in == 0)
// ------------------------------------------------------------
// *** NEW: write pointer ***
reg [1:0] wr_ptr;

wire row_start = valid_in && (pix_x_in == 12'd0);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        wr_ptr <= 2'd0;
    else if (row_start)
        wr_ptr <= (wr_ptr == 2'd2) ? 2'd0 : wr_ptr + 2'd1;
end

// Read-buffer indices for rows y-1 and y-2
// *** NEW: read pointer logic ***
wire [1:0] rd_ptr1 = (wr_ptr == 2'd0) ? 2'd2 :
                     (wr_ptr == 2'd1) ? 2'd0 : 2'd1;  // y-1
wire [1:0] rd_ptr2 = (wr_ptr == 2'd0) ? 2'd1 :
                     (wr_ptr == 2'd1) ? 2'd2 : 2'd0;  // y-2

// ------------------------------------------------------------
// Stage 0 – Write current pixel into line buffer
//           Issue read address for line buffers
// ------------------------------------------------------------
// *** NEW: line buffer write ***
always @(posedge clk) begin
    if (valid_in) begin
        lb_r[wr_ptr][pix_x_in] <= r_in;
        lb_g[wr_ptr][pix_x_in] <= g_in;
        lb_b[wr_ptr][pix_x_in] <= b_in;
    end
end

// Read address presented this cycle → data appears next cycle (Stage 1)
// *** NEW: read address register ***
reg [11:0] rd_addr_s0;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) rd_addr_s0 <= 12'd0;
    else        rd_addr_s0 <= pix_x_in;   // registered for synchronous RAM
end

// Synchronous RAM read (1-cycle latency)
// *** NEW: RAM read outputs ***
reg [7:0] s1_r1, s1_g1, s1_b1;  // row y-1
reg [7:0] s1_r2, s1_g2, s1_b2;  // row y-2

always @(posedge clk) begin
    s1_r1 <= lb_r[rd_ptr1][rd_addr_s0];
    s1_g1 <= lb_g[rd_ptr1][rd_addr_s0];
    s1_b1 <= lb_b[rd_ptr1][rd_addr_s0];
    s1_r2 <= lb_r[rd_ptr2][rd_addr_s0];
    s1_g2 <= lb_g[rd_ptr2][rd_addr_s0];
    s1_b2 <= lb_b[rd_ptr2][rd_addr_s0];
end

// ------------------------------------------------------------
// Pipeline delay chain for valid / coordinates
// (3 stages to match filter latency)
// *** NEW: pipeline delay registers ***
// ------------------------------------------------------------
reg [2:0]  v_pipe;
reg [11:0] x_pipe [0:2];
reg [11:0] y_pipe [0:2];

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        v_pipe    <= 3'd0;
        x_pipe[0] <= 12'd0; x_pipe[1] <= 12'd0; x_pipe[2] <= 12'd0;
        y_pipe[0] <= 12'd0; y_pipe[1] <= 12'd0; y_pipe[2] <= 12'd0;
    end else begin
        v_pipe    <= {v_pipe[1:0], valid_in};
        x_pipe[0] <= pix_x_in;  x_pipe[1] <= x_pipe[0];  x_pipe[2] <= x_pipe[1];
        y_pipe[0] <= pix_y_in;  y_pipe[1] <= y_pipe[0];  y_pipe[2] <= y_pipe[1];
    end
end

// ------------------------------------------------------------
// Stage 1 – Load horizontal sliding window
// Each row has a 3-element shift register.
// sr_bot = current row (row y)
// sr_mid = row y-1  (from line buffer)
// sr_top = row y-2  (from line buffer)
// *** NEW: sliding window shift registers ***
// ------------------------------------------------------------
// Current-row shift register (fed directly from r/g/b_in pipeline)
reg [7:0] cur_r_s0, cur_r_s1;  // 2-stage delay for current row
reg [7:0] cur_g_s0, cur_g_s1;
reg [7:0] cur_b_s0, cur_b_s1;

always @(posedge clk) begin
    cur_r_s0 <= r_in;   cur_r_s1 <= cur_r_s0;
    cur_g_s0 <= g_in;   cur_g_s1 <= cur_g_s0;
    cur_b_s0 <= b_in;   cur_b_s1 <= cur_b_s0;
end

// Horizontal shift registers for 3 rows (filled at Stage 1)
// [0] = x-2, [1] = x-1, [2] = x  (x is the center after 1-cycle delay)
reg [7:0] sr_bot_r [0:2], sr_bot_g [0:2], sr_bot_b [0:2]; // row y
reg [7:0] sr_mid_r [0:2], sr_mid_g [0:2], sr_mid_b [0:2]; // row y-1
reg [7:0] sr_top_r [0:2], sr_top_g [0:2], sr_top_b [0:2]; // row y-2

// Stage 1: shift the window (registered from Stage 0 RAM output + cur pipeline)
reg s1_valid;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        s1_valid <= 1'b0;
    end else begin
        s1_valid <= v_pipe[0];  // valid delayed 1 cycle

        // Bottom row (current): cur_r_s1 = r_in delayed 2 cycles = aligns with RAM output
        sr_bot_r[0] <= sr_bot_r[1]; sr_bot_r[1] <= sr_bot_r[2]; sr_bot_r[2] <= cur_r_s1;
        sr_bot_g[0] <= sr_bot_g[1]; sr_bot_g[1] <= sr_bot_g[2]; sr_bot_g[2] <= cur_g_s1;
        sr_bot_b[0] <= sr_bot_b[1]; sr_bot_b[1] <= sr_bot_b[2]; sr_bot_b[2] <= cur_b_s1;

        // Middle row (y-1): from RAM output s1_r1
        sr_mid_r[0] <= sr_mid_r[1]; sr_mid_r[1] <= sr_mid_r[2]; sr_mid_r[2] <= s1_r1;
        sr_mid_g[0] <= sr_mid_g[1]; sr_mid_g[1] <= sr_mid_g[2]; sr_mid_g[2] <= s1_g1;
        sr_mid_b[0] <= sr_mid_b[1]; sr_mid_b[1] <= sr_mid_b[2]; sr_mid_b[2] <= s1_b1;

        // Top row (y-2): from RAM output s1_r2
        sr_top_r[0] <= sr_top_r[1]; sr_top_r[1] <= sr_top_r[2]; sr_top_r[2] <= s1_r2;
        sr_top_g[0] <= sr_top_g[1]; sr_top_g[1] <= sr_top_g[2]; sr_top_g[2] <= s1_g2;
        sr_top_b[0] <= sr_top_b[1]; sr_top_b[1] <= sr_top_b[2]; sr_top_b[2] <= s1_b2;
    end
end

// ------------------------------------------------------------
// Stage 2 – Compute Gaussian (multiply-accumulate)
// Kernel applied to 3x3 window; center = [1][1]
// sum_r = p00 + 2*p01 + p02
//       + 2*p10 + 4*p11 + 2*p12
//       + p20 + 2*p21 + p22
// out  = sum >> 4
//
// Naming: sr_top[0]=top-left, sr_top[1]=top-mid, sr_top[2]=top-right
//         sr_mid[0]=mid-left, sr_mid[1]=center,  sr_mid[2]=mid-right
//         sr_bot[0]=bot-left, sr_bot[1]=bot-mid, sr_bot[2]=bot-right
// *** NEW: Gaussian computation ***
// ------------------------------------------------------------
reg [11:0] sum_r, sum_g, sum_b;  // max = 9*255 = 2295 < 4096, 12 bits enough
reg [7:0]  s2_r, s2_g, s2_b;
reg        s2_valid;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        s2_r <= 8'd0; s2_g <= 8'd0; s2_b <= 8'd0;
        s2_valid <= 1'b0;
    end else begin
        s2_valid <= s1_valid;

        sum_r = ({4'd0, sr_top_r[0]})          // 1 * top-left
              + ({3'd0, sr_top_r[1], 1'b0})    // 2 * top-mid
              + ({4'd0, sr_top_r[2]})           // 1 * top-right
              + ({3'd0, sr_mid_r[0], 1'b0})    // 2 * mid-left
              + ({2'd0, sr_mid_r[1], 2'b00})   // 4 * center
              + ({3'd0, sr_mid_r[2], 1'b0})    // 2 * mid-right
              + ({4'd0, sr_bot_r[0]})           // 1 * bot-left
              + ({3'd0, sr_bot_r[1], 1'b0})    // 2 * bot-mid
              + ({4'd0, sr_bot_r[2]});          // 1 * bot-right
        s2_r <= sum_r[11:4];  // divide by 16

        sum_g = ({4'd0, sr_top_g[0]})
              + ({3'd0, sr_top_g[1], 1'b0})
              + ({4'd0, sr_top_g[2]})
              + ({3'd0, sr_mid_g[0], 1'b0})
              + ({2'd0, sr_mid_g[1], 2'b00})
              + ({3'd0, sr_mid_g[2], 1'b0})
              + ({4'd0, sr_bot_g[0]})
              + ({3'd0, sr_bot_g[1], 1'b0})
              + ({4'd0, sr_bot_g[2]});
        s2_g <= sum_g[11:4];

        sum_b = ({4'd0, sr_top_b[0]})
              + ({3'd0, sr_top_b[1], 1'b0})
              + ({4'd0, sr_top_b[2]})
              + ({3'd0, sr_mid_b[0], 1'b0})
              + ({2'd0, sr_mid_b[1], 2'b00})
              + ({3'd0, sr_mid_b[2], 1'b0})
              + ({4'd0, sr_bot_b[0]})
              + ({3'd0, sr_bot_b[1], 1'b0})
              + ({4'd0, sr_bot_b[2]});
        s2_b <= sum_b[11:4];
    end
end

// ------------------------------------------------------------
// Output assignments
// Suppress border: first 2 rows and leftmost 1 pixel are invalid
// (not enough history for a complete 3x3 window)
// *** NEW: output with border masking ***
// ------------------------------------------------------------
assign valid_out  = s2_valid
                    && (y_pipe[2] >= 12'd2)   // need 2 previous rows
                    && (x_pipe[2] >= 12'd1);  // need 1 previous column

assign pix_x_out  = x_pipe[2];
assign pix_y_out  = y_pipe[2];
assign r_out      = valid_out ? s2_r : 8'd0;
assign g_out      = valid_out ? s2_g : 8'd0;
assign b_out      = valid_out ? s2_b : 8'd0;

endmodule
