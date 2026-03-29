`timescale 1ns/1ns
// ================================================================
// 红绿灯颜色检测模块 - HSV-like 抗AWB优化版（高级噪声抑制 + 自适应阈值）
// 输入: 摄像头RGB565像素流
// 输出: tl_result[1:0] 00=无 01=红 10=绿 11=黄
// 特点：
//   • 显著加强噪声抑制，无灯场景下误判为红/黄概率大幅降低
//   • 引入动态阈值与领先比例判断，提升精确度
//   • 仍纯逻辑、无乘法器，适合FPGA
// ================================================================
module traffic_detect (
    input             pclk,
    input             rst_n,
    input      [15:0] pixel_data,
    input             pixel_valid,
    input             frame_vsync,
    output reg [1:0]  tl_result,
    output reg        tl_valid
);

// ---- RGB565解包 ----
wire [7:0] R = {pixel_data[15:11], pixel_data[15:13]};
wire [7:0] G = {pixel_data[10:5],  pixel_data[10:9]};
wire [7:0] B = {pixel_data[4:0],   pixel_data[4:2]};

// ================================================================
// HSV-like 判断 + 高级噪声抑制
// ================================================================

wire [7:0] max_rgb = (R > G) ? ((R > B) ? R : B) : ((G > B) ? G : B);
wire [7:0] min_rgb = (R < G) ? ((R < B) ? R : B) : ((G < B) ? G : B);
wire [7:0] diff    = max_rgb - min_rgb;

wire bright     = (max_rgb > 8'd50);
wire saturated  = (diff > 8'd20);

// 红色：更严格的纯度要求
wire is_red = bright & saturated
            & (R == max_rgb)
            & (R > G + 8'd18)
            & (R > B + 8'd22)
            & (diff > 8'd30);          // 更高饱和度门槛

// 绿色：保持稳定
wire is_green = bright & saturated
              & (G == max_rgb)
              & (G > R + 8'd12)
              & (G > B + 8'd12);

// 黄色：进一步收紧，防止误判
wire is_yellow = bright & saturated
               & (R > 8'd68)
               & (G > 8'd68)
               & (B < max_rgb - 8'd25)
               & (((R > G) ? (R - G) : (G - R)) < 8'd32)
               & (diff > 8'd22);         // 黄色也要求一定饱和度

// ---- 帧边沿与辅助计数 ----
reg vsync_r1, vsync_r2;
always @(posedge pclk or negedge rst_n)
    if (!rst_n) begin vsync_r1<=0; vsync_r2<=0; end
    else begin vsync_r1<=frame_vsync; vsync_r2<=vsync_r1; end

wire frame_start = (~vsync_r2) & vsync_r1;
wire frame_end   =  vsync_r2  & (~vsync_r1);

reg [19:0] cnt_r, cnt_g, cnt_y;
reg [19:0] total_bright;   // 新增：统计有效亮像素总数，用于动态阈值

always @(posedge pclk or negedge rst_n) begin
    if (!rst_n) begin
        cnt_r <= 0; cnt_g <= 0; cnt_y <= 0;
        total_bright <= 0;
    end else if (frame_end) begin
        cnt_r <= 0; cnt_g <= 0; cnt_y <= 0;
        total_bright <= 0;
    end else if (pixel_valid) begin
        if (bright) total_bright <= total_bright + 1;   // 统计亮像素基数
        if (is_red    && cnt_r < 20'hfffff) cnt_r <= cnt_r + 1;
        if (is_green  && cnt_g < 20'hfffff) cnt_g <= cnt_g + 1;
        if (is_yellow && cnt_y < 20'hfffff) cnt_y <= cnt_y + 1;
    end
end

// ---- 动态阈值计算（更精确） ----
wire [19:0] dynamic_th = (total_bright > 20'd20000) ? 20'd6000 : 20'd3500;  
// 画面越亮，阈值越高（抑制强光噪点）

reg [1:0] frame_result;
reg       frame_valid;

always @(posedge pclk or negedge rst_n) begin
    if (!rst_n) begin
        frame_result <= 2'b00;
        frame_valid  <= 0;
    end else begin
        frame_valid <= 0;
        if (frame_start) begin
            frame_valid <= 1;
            if (cnt_r < dynamic_th && cnt_g < dynamic_th && cnt_y < dynamic_th)
                frame_result <= 2'b00;                    // 无
            else if (cnt_r >= (cnt_g + (dynamic_th >> 2)) &&   // 需领先约25%
                     cnt_r >= (cnt_y + (dynamic_th >> 2)))
                frame_result <= 2'b01; // 红
            else if (cnt_g >= cnt_r && cnt_g >= cnt_y)
                frame_result <= 2'b10; // 绿
            else
                frame_result <= 2'b11; // 黄
        end
    end
end

// ---- 防抖（保持3帧确认） ----
reg [1:0] last_res;
reg [1:0] same_cnt;

always @(posedge pclk or negedge rst_n) begin
    if (!rst_n) begin
        last_res  <= 0;
        same_cnt  <= 0;
        tl_result <= 0;
        tl_valid  <= 0;
    end else if (frame_valid) begin
        if (frame_result == last_res) begin
            if (same_cnt < 2'd2)
                same_cnt <= same_cnt + 1;
            else begin
                tl_result <= frame_result;
                tl_valid  <= 1;
            end
        end else begin
            same_cnt <= 0;
            last_res <= frame_result;
        end
    end
end

endmodule