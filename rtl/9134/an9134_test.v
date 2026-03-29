`timescale 1ns/1ps
module an9134_test
(
	input  clk,
	output hdmi_nreset,
	inout  hdmi_scl,
	inout  hdmi_sda
);


wire[9:0]                       lut_index;
wire[31:0]                      lut_data;
wire power_on_rst;
assign hdmi_nreset=~power_on_rst;

reset_power_on reset_power_on_m0(            
	.clk                        (clk                 ),               
	.user_rst                   (1'b0                     ),               //user reset high active
	.power_on_rst               (power_on_rst             )                //power on resethigh active     
);
//I2C master controller
i2c_config i2c_config_m0(
	.rst                        (power_on_rst             ),
	.clk                        (clk                      ),
	.clk_div_cnt                (16'd500                  ),
	.i2c_addr_2byte             (1'b0                     ),
	.lut_index                  (lut_index                ),
	.lut_dev_addr               (lut_data[31:24]          ),
	.lut_reg_addr               (lut_data[23:8]           ),
	.lut_reg_data               (lut_data[7:0]            ),
	.error                      (                         ),
	.done                       (                         ),
	.i2c_scl                    (hdmi_scl                 ),
	.i2c_sda                    (hdmi_sda                 )
);
//configure look-up table
lut_9134 lut_9134_m0(
	.lut_index                  (lut_index                ),
	.lut_data                   (lut_data                 )
);

endmodule 