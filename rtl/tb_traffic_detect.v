`timescale 1ns/1ns
// ================================================================
// Testbench: 验证 traffic_detect 红绿灯检测模块
// 仿真策略: 发送3帧"纯红"像素 → 等3帧防抖 → 检查输出是否为红(01)
//           再发3帧"纯绿"像素 → 检查输出是否为绿(10)
// ================================================================
module tb_traffic_detect;

// ---- 信号声明 ----
reg         pclk;
reg         rst_n;
reg  [15:0] pixel_data;
reg         pixel_valid;
reg         frame_vsync;
wire [1:0]  tl_result;
wire        tl_valid;

// ---- 实例化被测模块 ----
traffic_detect u_dut (
    .pclk        (pclk       ),
    .rst_n       (rst_n      ),
    .pixel_data  (pixel_data ),
    .pixel_valid (pixel_valid),
    .frame_vsync (frame_vsync),
    .tl_result   (tl_result  ),
    .tl_valid    (tl_valid   )
);

// ---- 时钟: 模拟 OV5640 像素时钟 ~25MHz -> 周期40ns ----
initial pclk = 0;
always #20 pclk = ~pclk;

// ================================================================
// 任务: 发送一帧像素
//   color: 1=红  2=绿  3=黄  0=黑(无色)
//   npix : 该颜色像素的数量 (需 >5000 才能超过检测阈值)
// ================================================================
task send_frame;
    input [1:0]  color;
    input [15:0] npix;
    integer i;
    begin
        // vsync 上升沿 = 帧开始 (计数器清零)
        @(negedge pclk);
        frame_vsync = 1;
        repeat(4) @(posedge pclk);

        // 发送 npix 个像素
        pixel_valid = 1;
        for (i = 0; i < npix; i = i + 1) begin
            case (color)
                // RGB565 编码:
                // 纯红: R[15:11]=11111 G[10:5]=000000 B[4:0]=00000 => 0xF800
                2'd1: pixel_data = 16'hF800;
                // 纯绿: R=0 G[10:5]=111111 B=0 => 0x07E0
                2'd2: pixel_data = 16'h07E0;
                // 黄:   R=11111 G=111111 B=0 => 0xFFE0
                2'd3: pixel_data = 16'hFFE0;
                // 黑:   全0
                default: pixel_data = 16'h0000;
            endcase
            @(posedge pclk);
        end
        pixel_valid = 0;
        pixel_data  = 0;

        // vsync 下降沿 = 帧结束 (触发判断)
        repeat(4) @(posedge pclk);
        frame_vsync = 0;
        repeat(10) @(posedge pclk); // 等待帧间隔
    end
endtask

// ================================================================
// 主测试序列
// ================================================================
initial begin
    // --- 初始化 ---
    rst_n       = 0;
    frame_vsync = 0;
    pixel_valid = 0;
    pixel_data  = 0;

    repeat(10) @(posedge pclk);
    rst_n = 1;           // 释放复位
    repeat(5)  @(posedge pclk);

    $display("=== 开始仿真 ===");

    // ---- 测试1: 连续3帧红色 (6000像素/帧 > 阈值5000) ----
    $display("[%0t ns] 发送第1帧红色...", $time);
    send_frame(1, 6000);
    $display("[%0t ns] 发送第2帧红色...", $time);
    send_frame(1, 6000);
    $display("[%0t ns] 发送第3帧红色...", $time);
    send_frame(1, 6000);

    repeat(20) @(posedge pclk);
    $display("[%0t ns] tl_result=%b tl_valid=%b  (期望: 01=红, valid=1)",
             $time, tl_result, tl_valid);
    if (tl_result == 2'b01)
        $display("✓ 红色检测 PASS");
    else
        $display("✗ 红色检测 FAIL");

    // ---- 测试2: 连续3帧绿色 ----
    $display("[%0t ns] 发送3帧绿色...", $time);
    send_frame(2, 6000);
    send_frame(2, 6000);
    send_frame(2, 6000);

    repeat(20) @(posedge pclk);
    $display("[%0t ns] tl_result=%b tl_valid=%b  (期望: 10=绿, valid=1)",
             $time, tl_result, tl_valid);
    if (tl_result == 2'b10)
        $display("✓ 绿色检测 PASS");
    else
        $display("✗ 绿色检测 FAIL");

    // ---- 测试3: 连续3帧黑色 (像素数少于阈值) ----
    $display("[%0t ns] 发送3帧黑色(无色)...", $time);
    send_frame(0, 6000); // 全黑，不满足任何颜色条件
    send_frame(0, 6000);
    send_frame(0, 6000);

    repeat(20) @(posedge pclk);
    $display("[%0t ns] tl_result=%b tl_valid=%b  (期望: 00=无, valid=1)",
             $time, tl_result, tl_valid);
    if (tl_result == 2'b00)
        $display("✓ 无色检测 PASS");
    else
        $display("✗ 无色检测 FAIL");

    $display("=== 仿真结束 ===");
    $finish;
end

// ---- 可选: 超时保护 (防止仿真卡死) ----
initial begin
    #10_000_000; // 10ms超时
    $display("!!! 仿真超时，强制结束 !!!");
    $finish;
end

endmodule
