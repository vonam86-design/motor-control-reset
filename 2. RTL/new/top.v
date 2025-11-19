`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2024/11/02 18:11:05
// Design Name: 
// Module Name: top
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


module top(
    input                   sys_clk_pin_i       ,

    // --- XADC 模拟输入接口 ---
    // 注意：这些引脚需要在 XDC 约束文件中绑定到对应的 AD 模拟管脚
    // VP/VN 是专用引脚，VAUX 是复用引脚
    input                   xadc_vp_in          ,
    input                   xadc_vn_in          ,
    input                   xadc_vauxp2         ,
    input                   xadc_vauxn2         ,

    // --- MA702 磁编码器 SPI 接口 ---
    output                  ma702_spi_cs_pin_o  ,      
    output                  ma702_spi_sclk_pin_o,    
    output                  ma702_spi_mosi_pin_o,   
    input                   ma702_spi_miso_pin_i,


    //无刷电机驱动 IO
    output                  svpwm_en_pin_o      ,
    output                  svpwm_u_pin_o       ,
    output                  svpwm_v_pin_o       ,
    output                  svpwm_w_pin_o       ,

    output                  INAL                ,
    output                  INBL                ,
    output                  INCL                ,

    //UART IO
    output                  uart_tx_pin_o       ,
    //LED IO
    output                  led_pin_o                        
);

wire sys_clk_i  ;
wire sys_clk_40M_i;
wire sys_rst_n_i;


wire signed[31:0]       foc_Iq_aim_i                    ;
wire signed[31:0]       foc_Iq_pid_p_i                  ;
wire signed[31:0]       foc_Iq_pid_i_i                  ;
wire signed[31:0]       foc_Id_aim_i                    ;
wire signed[31:0]       foc_Id_pid_p_i                  ;
wire signed[31:0]       foc_Id_pid_i_i                  ;
wire signed[31:0]       foc_speed_aim_i                 ;
wire signed[31:0]       foc_speed_pid_p_i               ;
wire signed[31:0]       foc_speed_pid_i_i               ;
wire signed[31:0]       foc_position_aim_i              ;
wire signed[31:0]       foc_position_pid_p_i            ;
wire signed[31:0]       foc_position_pid_i_i            ;
wire[7:0]               wavedata_sel_i                  ;


clk_wiz_0  clk_wiz_0_1
 (
  // Clock out ports
  .clk_out1     (   sys_clk_i           ),
  .clk_out2     (   sys_clk_40M_i       ),
  // Status and control signals
  .locked       (   sys_rst_n_i         ),
 // Clock in ports
  .clk_in1      (   sys_clk_pin_i       )
 );


wire[31:0]              foc_mode;
wire[31:0]              foc_calibration_en;
wire signed[31:0]       foc_open_uq_i              ;
wire signed[31:0]       foc_open_ud_i              ;


// VIO 用于在线调试参数，不需要修改，继续复用
vio_0 vio_01(
    .clk        (    sys_clk_i                  ),
    .probe_out0 (    foc_mode                   ),
    .probe_out1 (    foc_calibration_en         ),
    .probe_out2 (    foc_open_uq_i              ),
    .probe_out3 (    foc_open_ud_i              ),
    .probe_out4 (    foc_Iq_aim_i               ),
    .probe_out5 (    foc_Iq_pid_p_i             ),
    .probe_out6 (    foc_Iq_pid_i_i             ),
    .probe_out7 (    foc_Id_aim_i               ),
    .probe_out8 (    foc_Id_pid_p_i             ),
    .probe_out9 (    foc_Id_pid_i_i             ),
    .probe_out10(    foc_speed_aim_i            ),
    .probe_out11(    foc_speed_pid_p_i          ),
    .probe_out12(    foc_speed_pid_i_i          ),
    .probe_out13(    foc_position_aim_i         ),
    .probe_out14(    foc_position_pid_p_i       ),
    .probe_out15(    foc_position_pid_i_i       ),
    .probe_out16(    wavedata_sel_i             )

);


//led呼吸灯
led_breathe led_breathe_hp(
    .sys_clk_i                      (       sys_clk_i                   ),
    .sys_rst_n_i                    (       sys_rst_n_i                 ),
    .led_o                          (       led_pin_o                   )
);


// --- [修改] 实例化 motor_top，适配新接口 ---
motor_top motor_top_hp(   
    .sys_clk_i                      (       sys_clk_i                   ),
    .sys_rst_n_i                    (       sys_rst_n_i                 ),

    //外部配置参数输入 (来自 VIO)
    .foc_mode_i                     (       foc_mode                    ),
    .foc_calibration_en_i           (       foc_calibration_en          ),
    .foc_open_uq_i                  (       foc_open_uq_i               ),
    .foc_open_ud_i                  (       foc_open_ud_i               ),
    .foc_Iq_aim_i                   (       foc_Iq_aim_i                ),
    .foc_Iq_pid_p_i                 (       foc_Iq_pid_p_i              ),
    .foc_Iq_pid_i_i                 (       foc_Iq_pid_i_i              ),
    .foc_Id_aim_i                   (       foc_Id_aim_i                ),
    .foc_Id_pid_p_i                 (       foc_Id_pid_p_i              ),
    .foc_Id_pid_i_i                 (       foc_Id_pid_i_i              ),
    .foc_speed_aim_i                (       foc_speed_aim_i             ),
    .foc_speed_pid_p_i              (       foc_speed_pid_p_i           ),
    .foc_speed_pid_i_i              (       foc_speed_pid_i_i           ),
    .foc_position_aim_i             (       foc_position_aim_i          ),
    .foc_position_pid_p_i           (       foc_position_pid_p_i        ),
    .foc_position_pid_i_i           (       foc_position_pid_i_i        ),

    .wavedata_sel_i                 (       wavedata_sel_i              ),

    //串口
    .uart_tx_pin_o                  (       uart_tx_pin_o               ),


    // --- XADC 物理接口连接 ---
    // 请确保 XDC 约束中，vp/vn 不分配管脚(专用)，vauxp2/n2 分配到具体IO
    .xadc_vp_in                     (       xadc_vp_in                  ),
    .xadc_vn_in                     (       xadc_vn_in                  ),
    .xadc_vauxp2                    (       xadc_vauxp2                 ),
    .xadc_vauxn2                    (       xadc_vauxn2                 ),


    // --- MA702 物理接口连接 ---
    .ma702_cs_pin_o                 (       ma702_spi_cs_pin_o          ),
    .ma702_sclk_pin_o               (       ma702_spi_sclk_pin_o        ),
    .ma702_mosi_pin_o               (       ma702_spi_mosi_pin_o        ),
    .ma702_miso_pin_i               (       ma702_spi_miso_pin_i        ),

    //电机UVW引脚输出
    .svpwm_en_o                     (       svpwm_en_pin_o              ),
    .svpwm_u_pin_o                  (       svpwm_u_pin_o               ),
    .svpwm_v_pin_o                  (       svpwm_v_pin_o               ),
    .svpwm_w_pin_o                  (       svpwm_w_pin_o               )
);

assign INAL = svpwm_en_pin_o;
assign INBL = svpwm_en_pin_o;
assign INCL = svpwm_en_pin_o;
endmodule