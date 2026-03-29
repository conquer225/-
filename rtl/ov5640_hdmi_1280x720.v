`timescale  1ns/1ns
module  ov5640_hdmi_1280x720
(
    input   wire            sys_clk     ,
    input   wire            sys_rst_n   ,
//CMOS
    input   wire    [7:0]   ov5640_data   ,
    input   wire            ov5640_vsync  ,
    input   wire            ov5640_href   ,
    input   wire            ov5640_pclk   ,
    output  wire            ov5640_rst_n  ,
    output  wire            ov5640_pwdn   ,
    output  wire            sccb_scl    ,
    inout   wire            sccb_sda    ,
    output  wire            ov5640_xclk ,
//SDRAM
    output  wire            sdram_clk   ,
    output  wire            sdram_cke   ,
    output  wire            sdram_cs_n  ,
    output  wire            sdram_ras_n ,
    output  wire            sdram_cas_n ,
    output  wire            sdram_we_n  ,
    output  wire    [1:0]   sdram_ba    ,
    output  wire    [12:0]  sdram_addr  ,
    inout   wire    [15:0]  sdram_dq    ,
//HDMI
    output  wire            hdmi_nreset,
    inout   wire            hdmi_scl,
    inout   wire            hdmi_sda,
    output  wire            hdmi_clk,
    output  wire            hdmi_hs,
    output  wire            hdmi_vs,
    output  wire            hdmi_de,
    output  wire    [23:0]  hdmi_d      ,
// === 新增: LED指示灯 (低电平点亮) ===
    output  wire    [3:0]   led
);

//parameter
parameter   H_PIXEL = 1280;
parameter   V_PIXEL = 720 ;

//wire
wire    [1:0]   sdram_dqm       ;
wire            clk_125m        ;
wire            clk_125m_shift  ;
wire            clk_25m         ;
wire            clk_24m         ;
wire            clk_50m         ;   // PLL输出，声明防止警告
wire            locked1         ;
wire            clk_74m         ;
wire            locked2         ;
wire            rst_n           ;
wire            sdram_init_done ;
wire            cfg_done        ;
wire            sys_init_done   ;
wire    [15:0]  image_data      ;
wire            image_data_en   ;
wire    [15:0]  vga_rgb         ;
wire            rdreq           ;
wire    [7:0]   vga_r           ;
wire    [7:0]   vga_g           ;
wire    [7:0]   vga_b           ;
wire    [11:0]  pix_x           ;   // vga_ctrl输出的水平像素坐标
wire    [11:0]  pix_y           ;   // vga_ctrl输出的垂直像素坐标
wire            rgb_valid_w     ;   // vga_ctrl输出的有效区域标志

// === 新增: 颜色检测与OSD信号 ===
wire    [1:0]   tl_result       ;   // 00=无 01=红 10=绿 11=黄
wire            tl_valid        ;
wire    [7:0]   osd_r, osd_g, osd_b;

// === 新增: 高斯滤波输出信号 ===
wire    [7:0]   gauss_r, gauss_g, gauss_b;
wire            gauss_valid     ;
wire    [11:0]  gauss_pix_x, gauss_pix_y;

//assign
assign  ov5640_pwdn  = 1'b0;
assign  ov5640_rst_n = 1'b1;
assign  rst_n        = (sys_rst_n & locked1 & locked2);
assign  sys_init_done= sdram_init_done & cfg_done;
assign  ov5640_xclk  = clk_24m;

assign  hdmi_clk = ~clk_74m;
// === 改动: hdmi_d 输出OSD叠加后的颜色 ===
assign  hdmi_d   = {osd_r, osd_g, osd_b};

// === 新增: LED指示（低电平点亮）===
// LED1=红灯亮, LED2=绿灯亮, LED3=黄灯亮, LED4=未检测亮
assign led[0] = ~(tl_result == 2'b01);
assign led[1] = ~(tl_result == 2'b10);
assign led[2] = ~(tl_result == 2'b11);
assign led[3] = ~(tl_result == 2'b00);

//------------- clk_gen_inst -------------
clk_gen clk_gen_inst
(
    .areset (~sys_rst_n     ),
    .inclk0 (sys_clk        ),
    .c0     (clk_125m       ),
    .c1     (clk_125m_shift ),
    .c2     (clk_25m        ),
    .c3     (clk_50m        ),
    .locked (locked1        )
);

//------------- clk_hdmi_inst -------------
clk_hdmi    clk_hdmi_inst
(
    .areset (~sys_rst_n),
    .inclk0 (sys_clk    ),
    .c0     (clk_74m    ),
    .c1     (clk_24m    ),
    .locked (locked2    )
);

//------------- ov5640_top_inst -------------
ov5640_top  ov5640_top_inst
(
    .sys_clk         (clk_25m       ),
    .sys_rst_n       (rst_n         ),
    .sys_init_done   (sys_init_done ),

    .ov5640_pclk     (ov5640_pclk     ),
    .ov5640_href     (ov5640_href     ),
    .ov5640_vsync    (ov5640_vsync    ),
    .ov5640_data     (ov5640_data     ),

    .cfg_done        (cfg_done      ),
    .sccb_scl        (sccb_scl      ),
    .sccb_sda        (sccb_sda      ),
    .ov5640_wr_en    (image_data_en ),
    .ov5640_data_out (image_data    )
);

//------------- sdram_top_inst -------------
sdram_top   sdram_top_inst
(
    .sys_clk            (clk_125m       ),
    .clk_out            (clk_125m_shift ),
    .sys_rst_n          (rst_n          ),
    .wr_fifo_wr_clk     (ov5640_pclk      ),
    .wr_fifo_wr_req     (image_data_en  ),
    .wr_fifo_wr_data    (image_data     ),
    .sdram_wr_b_addr    (24'd0          ),
    .sdram_wr_e_addr    (H_PIXEL*V_PIXEL),
    .wr_burst_len       (10'd512        ),
    .wr_rst             (~rst_n         ),
    .rd_fifo_rd_clk     (clk_74m        ),
    .rd_fifo_rd_req     (rdreq          ),
    .rd_fifo_rd_data    (vga_rgb        ),
    .sdram_rd_b_addr    (24'd0          ),
    .sdram_rd_e_addr    (H_PIXEL*V_PIXEL),
    .rd_burst_len       (10'd512        ),
    .rd_fifo_num        (               ),
    .rd_rst             (~rst_n         ),
    .read_valid         (1'b1           ),
    .pingpang_en        (1'b1           ),
    .init_end           (sdram_init_done),
    .sdram_clk          (sdram_clk      ),
    .sdram_cke          (sdram_cke      ),
    .sdram_cs_n         (sdram_cs_n     ),
    .sdram_ras_n        (sdram_ras_n    ),
    .sdram_cas_n        (sdram_cas_n    ),
    .sdram_we_n         (sdram_we_n     ),
    .sdram_ba           (sdram_ba       ),
    .sdram_addr         (sdram_addr     ),
    .sdram_dq           (sdram_dq       ),
    .sdram_dqm          (sdram_dqm      )
);

//------------- vga_ctrl_inst -------------
vga_ctrl    vga_ctrl_inst
(
    .vga_clk     (clk_74m   ),
    .sys_rst_n   (rst_n     ),
    .pix_data    ({vga_rgb[15:11], 3'd0, vga_rgb[10:5], 2'd0,
                    vga_rgb[4:0], 3'd0}),

    .pix_data_req(rdreq     ),
    .hsync       (hdmi_hs   ),
    .vsync       (hdmi_vs   ),
    .rgb_valid   (rgb_valid_w),   // 改用内部信号
    .red         (vga_r     ),
    .green       (vga_g     ),
    .blue        (vga_b     ),
    .pix_x       (pix_x     ),   // 新增端口
    .pix_y       (pix_y     )    // 新增端口
);

assign hdmi_de = rgb_valid_w;

//------------- an9134_test_inst -------------
an9134_test an9134_test_inst
(
    .clk        (clk_74m    ),
    .hdmi_nreset(hdmi_nreset),
    .hdmi_scl   (hdmi_scl   ),
    .hdmi_sda   (hdmi_sda   )
);

//------------- gaussian_filter_inst -------------
// === 新增: 高斯滤波模块（插入在vga_ctrl输出与osd_box输入之间）===
gaussian_filter u_gaussian_filter
(
    .clk       (clk_74m    ),
    .rst_n     (rst_n      ),
    .valid_in  (rgb_valid_w),
    .pix_x_in  (pix_x      ),
    .pix_y_in  (pix_y      ),
    .r_in      (vga_r      ),
    .g_in      (vga_g      ),
    .b_in      (vga_b      ),
    .valid_out (gauss_valid ),
    .pix_x_out (gauss_pix_x),
    .pix_y_out (gauss_pix_y),
    .r_out     (gauss_r    ),
    .g_out     (gauss_g    ),
    .b_out     (gauss_b    )
);

// === 新增: 红绿灯颜色检测 ===
traffic_detect u_traffic_detect
(
    .pclk        (ov5640_pclk  ),
    .rst_n       (rst_n        ),
    .pixel_data  (image_data   ),
    .pixel_valid (image_data_en),
    .frame_vsync (ov5640_vsync ),
    .tl_result   (tl_result    ),
    .tl_valid    (tl_valid     )
);

// === 新增: OSD叠加（彩色边框 + 交通灯图标）===
osd_box u_osd_box
(
    .pix_clk   (clk_74m     ),
    .rst_n     (rst_n       ),
    .tl_result (tl_result   ),
    .orig_r    (gauss_r     ),  // 修改: 高斯滤波后图像
    .orig_g    (gauss_g     ),
    .orig_b    (gauss_b     ),
    .rgb_valid (gauss_valid ),  // 修改: 滤波延迟对齐的valid
    .pix_x     (gauss_pix_x),  // 修改: 延迟对齐的坐标
    .pix_y     (gauss_pix_y),
    .out_r     (osd_r       ),
    .out_g     (osd_g       ),
    .out_b     (osd_b       )
);

endmodule
