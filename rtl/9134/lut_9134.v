module lut_9134(
	input[9:0]             lut_index, // Look-up table index address
	output reg[31:0]       lut_data   // I2C device address register address register data
);

always@(*)
begin
	case(lut_index)
		8'd0: lut_data <= {8'h76,8'h00,8'h08,8'h35};
		8'd1: lut_data <= {8'h7e,8'h00,8'h2f,8'h00};
		default:lut_data <= {8'hff,16'hffff,8'hff};
	endcase
end


endmodule 