`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2024/11/12 14:16:14
// Design Name: 
// Module Name: adc2Voltage
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////



//将ADC值转换为电流值
module adc2Voltage(
    input               sys_clk_i               ,
    input               sys_rst_n_i             ,

    input               adc2voltage_en_i        ,
    input[11:0]         adc_offset_value_i      ,
    input[11:0]         ad7928_value0_o         ,
    input[11:0]         ad7928_value1_o         ,
    input[11:0]         ad7928_value2_o         
);








endmodule
