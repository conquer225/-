`timescale 1ns/1ns
// ================================================================
// OSD叠加模块: 在画面上加彩色边框 + 交通灯图标
// pix_x/pix_y: 有效显示区域内的像素坐标 (0~1279, 0~719)
// ================================================================
module osd_box (
    input             pix_clk,
    input             rst_n,
    input      [1:0]  tl_result,   // 检测结果
    input      [7:0]  orig_r,
    input      [7:0]  orig_g,
    input      [7:0]  orig_b,
    input             rgb_valid,   // 当前像素在有效显示区
    input      [11:0] pix_x,       // 0~1279
    input      [11:0] pix_y,       // 0~719
    output reg [7:0]  out_r,
    output reg [7:0]  out_g,
    output reg [7:0]  out_b
);

// ---- 边框(40像素宽) ----
parameter BORDER   = 12'd40;
parameter H_MAX    = 12'd1279;
parameter V_MAX    = 12'd719;

wire in_border = rgb_valid && (
    pix_x < BORDER || pix_x > H_MAX - BORDER ||
    pix_y < BORDER || pix_y > V_MAX - BORDER
);

// 边框颜色
wire [7:0] bdr_r = (tl_result==2'b01) ? 8'hFF :
                   (tl_result==2'b10) ? 8'h00 :
                   (tl_result==2'b11) ? 8'hFF : 8'h60;
wire [7:0] bdr_g = (tl_result==2'b01) ? 8'h00 :
                   (tl_result==2'b10) ? 8'hFF :
                   (tl_result==2'b11) ? 8'hFF : 8'h60;
wire [7:0] bdr_b = 8'h00;

// ---- 交通灯图标（右上角）----
// 图标区域: x∈[1130,1230), y∈[50,280)  共100x230像素
parameter ICON_X1  = 12'd1130;
parameter ICON_X2  = 12'd1230;
parameter ICON_Y1  = 12'd50;
parameter ICON_Y2  = 12'd280;
parameter LAMP_CX  = 12'd1180; // 灯的X中心
parameter RED_CY   = 12'd100;  // 红灯Y中心
parameter YEL_CY   = 12'd165;  // 黄灯Y中心
parameter GRN_CY   = 12'd230;  // 绿灯Y中心
parameter LAMP_R   = 12'd28;   // 灯的半径

wire in_icon = rgb_valid
             && (pix_x >= ICON_X1) && (pix_x < ICON_X2)
             && (pix_y >= ICON_Y1) && (pix_y < ICON_Y2);

// 到灯中心的曼哈顿距离（近似圆）
wire [11:0] dx   = (pix_x >= LAMP_CX) ? pix_x - LAMP_CX : LAMP_CX - pix_x;
wire [11:0] dy_r = (pix_y >= RED_CY ) ? pix_y - RED_CY  : RED_CY  - pix_y;
wire [11:0] dy_y = (pix_y >= YEL_CY ) ? pix_y - YEL_CY  : YEL_CY  - pix_y;
wire [11:0] dy_g = (pix_y >= GRN_CY ) ? pix_y - GRN_CY  : GRN_CY  - pix_y;

wire in_red_lamp = in_icon && (dx + dy_r <= LAMP_R);
wire in_yel_lamp = in_icon && (dx + dy_y <= LAMP_R);
wire in_grn_lamp = in_icon && (dx + dy_g <= LAMP_R);

// 图标像素颜色
wire [7:0] icon_r, icon_g, icon_b;

assign icon_r = in_red_lamp ? ((tl_result==2'b01) ? 8'hFF : 8'h28) :
                in_yel_lamp ? ((tl_result==2'b11) ? 8'hFF : 8'h28) :
                in_grn_lamp ? 8'h00 :
                in_icon     ? 8'h18 : 8'h00;

assign icon_g = in_red_lamp ? 8'h00 :
                in_yel_lamp ? ((tl_result==2'b11) ? 8'hFF : 8'h28) :
                in_grn_lamp ? ((tl_result==2'b10) ? 8'hFF : 8'h28) :
                in_icon     ? 8'h18 : 8'h00;

assign icon_b = 8'h00;

// ---- 像素合成（优先级: 图标 > 边框 > 原始图像）----
always @(posedge pix_clk or negedge rst_n) begin
    if (!rst_n) begin
        out_r <= 0; out_g <= 0; out_b <= 0;
    end else if (in_icon) begin
        out_r <= icon_r; out_g <= icon_g; out_b <= icon_b;
    end else if (in_border) begin
        out_r <= bdr_r; out_g <= bdr_g; out_b <= bdr_b;
    end else begin
        out_r <= orig_r; out_g <= orig_g; out_b <= orig_b;
    end
end

endmodule
