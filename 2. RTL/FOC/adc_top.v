// 定义时间单位为 1ns，时间精度为 1ps
`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2024/11/13 12:02:07
// Design Name: 
// Module Name: adc_top
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: ADC顶层控制模块，用于驱动AD7928芯片并处理数据。
//              支持失调校准和常规数据转换。
// 
// Dependencies: ad7928_driver, adc2IaIbIc
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module adc_top(
    // 全局时钟和复位信号
    input                   sys_clk_i               , // 系统时钟
    input                   sys_rst_n_i             , // 系统复位（低电平有效）

    // 用户接口 - 控制信号
    input                   adc_offset_detect_req_i , // ADC失调校准请求
    input                   adc_convert_req_i       , // ADC常规转换请求
    output reg              adc_offset_detect_ack_o , // ADC失调校准完成应答
    output                  adc_convert_ack_o       , // ADC常规转换完成应答


    // 用户接口 - 数据输出
    output signed[31:0]     Ia_o                    , // A相电流输出
    output signed[31:0]     Ib_o                    , // B相电流输出
    output signed[31:0]     Ic_o                    , // C相电流输出
    output[15:0]            voltage_o               , // 电压输出 (注意：此版本代码中voltage_o未被驱动)
    
    // ADC芯片物理引脚接口
    output                  ad7928_cs_pin_o         , // AD7928片选信号
    output                  ad7928_sclk_pin_o       , // AD7928串行时钟
    output                  ad7928_mosi_pin_o       , // AD7928主出从入数据
    input                   ad7928_miso_pin_i         // AD7928主入从出数据
);

//================================================================
// 内部信号定义
//================================================================

// 内部模块接口信号
reg         adc2IaIbIc_req; // 请求`adc2IaIbIc`模块进行数据处理
wire        adc2IaIbIc_ack; // `adc2IaIbIc`模块处理完成的应答信号

reg         ad7928_convert_en;   // AD7928驱动模块的使能信号
reg         ad7929_convert_wait; // 用于在失调校准期间防止重复触发的等待标志 (命名可能应为ad7928)
wire        ad7928_convert_ack;  // AD7928驱动模块转换完成的应答信号

// 从ADC驱动模块获取的原始数据
wire[11:0]  adc_channel_u;       // U相电流的原始ADC值
wire[11:0]  adc_channel_v;       // V相电流的原始ADC值
wire[11:0]  adc_channel_w;       // W相电流的原始ADC值
wire[11:0]  adc_channel_voltage; // 电压的原始ADC值

// 用于失调校准的累加器
reg[31:0]   adc_channel_u_sum; // U相ADC值累加和
reg[31:0]   adc_channel_v_sum; // V相ADC值累加和
reg[31:0]   adc_channel_w_sum; // W相ADC值累加和

// 存储计算出的失调值
reg[15:0]  adc_channel_u_offset; // U相电流的失调值
reg[15:0]  adc_channel_v_offset; // V相电流的失调值
reg[15:0]  adc_channel_w_offset; // W相电流的失调值

// 失调校准采样计数器
reg[15:0]    offset_convert_cnt; // 计数器，用于记录校准期间的采样次数


//================================================================
// 逻辑实现
//================================================================

// 常规转换完成应答信号：当`adc2IaIbIc`模块处理完数据后，该信号有效
assign adc_convert_ack_o = ( adc2IaIbIc_ack == 1'b1) ? 1'b1 : 1'b0;


// ad7929_convert_wait 逻辑：用于在失调校准请求期间产生一个单脉冲触发
// 当校准请求`adc_offset_detect_req_i`到来时，`ad7929_convert_wait`置1，
// 直到ADC转换完成(`ad7928_convert_ack`)，它才清零。这可以防止在一次请求期间重复启动校准。
always@( posedge sys_clk_i or negedge sys_rst_n_i ) begin
    if( sys_rst_n_i == 1'b0 )
        ad7929_convert_wait <= 1'b0;
    else if( ad7928_convert_ack == 1'b1 ) // ADC转换完成后，清除等待标志
        ad7929_convert_wait <= 1'b0;
    else if( ad7929_convert_wait == 1'b0 && adc_offset_detect_req_i == 1'b1 ) // 在非等待状态下收到校准请求，设置等待标志
        ad7929_convert_wait <= 1'b1;
    else // 保持当前状态
        ad7929_convert_wait <= ad7929_convert_wait;
end

// ad7928_convert_en 逻辑：ADC转换使能信号
// 无论是失调校准请求还是常规转换请求，都会触发ADC转换。
always@( posedge sys_clk_i or negedge sys_rst_n_i ) begin
    if( sys_rst_n_i == 1'b0 )
        ad7928_convert_en <= 1'b0;
    // 在失调校准模式下，`ad7929_convert_wait`会锁住状态，防止`ad7928_convert_en`持续为高
    else if( ad7929_convert_wait == 1'b1 ) 
        ad7928_convert_en <= 1'b0;
    else if( adc_offset_detect_req_i == 1'b1 ) // 收到失调校准请求，使能ADC
        ad7928_convert_en <= 1'b1;
    else if( adc_convert_req_i == 1'b1 ) // 收到常规转换请求，使能ADC
        ad7928_convert_en <= 1'b1;
    else // 默认情况下，禁止ADC转换
        ad7928_convert_en <= 1'b0;
end

// adc_offset_detect_ack_o 逻辑：失调校准完成应答
// 当校准请求有效，并且采样计数器达到4095（即完成4096次采样），
// 并且最后一次ADC转换也完成后，产生一个时钟周期的应答脉冲。
always @( posedge sys_clk_i or negedge sys_rst_n_i ) begin
    if( sys_rst_n_i == 1'b0 )
        adc_offset_detect_ack_o <= 1'b0;
    else if( adc_offset_detect_req_i == 1'b1 && offset_convert_cnt == 'd4095 && ad7928_convert_ack == 1'b1) 
        adc_offset_detect_ack_o <= 1'b1;
    else
        adc_offset_detect_ack_o <= 1'b0;
end

// offset_convert_cnt 逻辑：失调校准采样计数器
// 当失调校准请求有效时，每次ADC转换完成 (`ad7928_convert_ack`)，计数器加1。
// 当校准请求无效时，计数器清零。
always@( posedge sys_clk_i or negedge sys_rst_n_i ) begin
    if( sys_rst_n_i == 1'b0 )
        offset_convert_cnt <= 'd0;
    else if( adc_offset_detect_req_i == 1'b1 )
        if( ad7928_convert_ack == 1'b1 )
            offset_convert_cnt <= offset_convert_cnt + 1'b1;
        else // 如果ADC未完成，保持计数值不变
            offset_convert_cnt <= offset_convert_cnt;
    else // 如果没有校准请求，计数器复位
        offset_convert_cnt <= 'd0;
end

// ADC值累加逻辑：用于计算校准期间的总和
// 当失调校准请求有效时，每次ADC转换完成后，将新的采样值累加到总和中。
// 当校准请求无效时，累加器清零。
always@( posedge sys_clk_i or negedge sys_rst_n_i ) begin
    if( sys_rst_n_i == 1'b0 ) begin
        adc_channel_u_sum <= 'd0;
        adc_channel_v_sum <= 'd0;
        adc_channel_w_sum <= 'd0;
    end
    else if( adc_offset_detect_req_i == 1'b1  ) begin
        if( ad7928_convert_ack == 1'b1 ) begin
            adc_channel_u_sum <= adc_channel_u_sum + adc_channel_u;
            adc_channel_v_sum <= adc_channel_v_sum + adc_channel_v;
            adc_channel_w_sum <= adc_channel_w_sum + adc_channel_w;
        end
        else begin // 如果ADC未完成，保持累加值不变
            adc_channel_u_sum <= adc_channel_u_sum;
            adc_channel_v_sum <= adc_channel_v_sum;
            adc_channel_w_sum <= adc_channel_w_sum;
        end
    end
    else begin // 如果没有校准请求，累加器复位
        adc_channel_u_sum <= 'd0;
        adc_channel_v_sum <= 'd0;
        adc_channel_w_sum <= 'd0;
    end
end


// 失调值计算与存储逻辑
// 当失调校准完成 (`adc_offset_detect_ack_o`为高) 时，计算并更新失调值。
// 计算方法：总和右移12位（相当于除以4096），得到平均值，然后再减去一个小的修正值。
always@( posedge sys_clk_i or negedge sys_rst_n_i ) begin
    if( sys_rst_n_i == 1'b0 ) begin // 复位时，加载一个默认的失调值
        adc_channel_u_offset <= 'd1861;
        adc_channel_v_offset <= 'd1861;
        adc_channel_w_offset <= 'd1861;
    end
    else if( adc_offset_detect_ack_o == 1'b1  ) begin // 校准完成后更新失调值
        // 平均值 = 总和 / 4096，即右移12位
        adc_channel_u_offset <= ( adc_channel_u_sum >> 12 ) - 'd16;
        adc_channel_v_offset <= ( adc_channel_v_sum >> 12 ) - 'd16;
        adc_channel_w_offset <= ( adc_channel_w_sum >> 12 ) - 'd8;
    end
    else begin // 其他情况保持不变
        adc_channel_u_offset <= adc_channel_u_offset;
        adc_channel_v_offset <= adc_channel_v_offset;
        adc_channel_w_offset <= adc_channel_w_offset;
    end
end


// adc2IaIbIc_req 逻辑：触发数据处理模块
// 每次ADC转换完成 (`ad7928_convert_ack`)，就产生一个时钟周期的脉冲，
// 请求 `adc2IaIbIc` 模块对新采集的数据进行处理。
always@( posedge sys_clk_i or negedge sys_rst_n_i ) begin
    if( sys_rst_n_i == 1'b0 )
        adc2IaIbIc_req <= 1'b0; 
    else if( ad7928_convert_ack == 1'b1 )   
        adc2IaIbIc_req <= 1'b1;
    else
        adc2IaIbIc_req <= 1'b0;
end


//================================================================
// 模块实例化
//================================================================

// 实例化数据处理模块 `adc2IaIbIc`
// 该模块负责将带有偏移的ADC原始值转换为最终的电流值Ia, Ib, Ic。
adc2IaIbIc adc2IaIbIc_hp(
    .sys_clk_i                  (   sys_clk_i                   ),
    .sys_rst_n_i                (   sys_rst_n_i                 ), 

    .adc2IaIbIc_req_i           (   adc2IaIbIc_req              ), // 输入：处理请求
    .adc2IaIbIc_ack_o           (   adc2IaIbIc_ack              ), // 输出：处理完成应答

    .adc_channel_u_i            (   adc_channel_u               ), // 输入：U相原始ADC值
    .adc_channel_v_i            (   adc_channel_v               ), // 输入：V相原始ADC值
    .adc_channel_w_i            (   adc_channel_w               ), // 输入：W相原始ADC值

    .adc_channel_u_offset_i     (   adc_channel_u_offset        ), // 输入：U相失调值
    .adc_channel_v_offset_i     (   adc_channel_v_offset        ), // 输入：V相失调值
    .adc_channel_w_offset_i     (   adc_channel_w_offset        ), // 输入：W相失调值
    
    .Ia_o                       (   Ia_o                        ), // 输出：A相电流
    .Ib_o                       (   Ib_o                        ), // 输出：B相电流
    .Ic_o                       (   Ic_o                        )  // 输出：C相电流
);


// 实例化AD7928驱动模块
// 该模块负责底层的SPI通信，根据上层指令完成多通道的ADC转换。
ad7928_driver #(
    .AD7928_CHANNEL_NUM         (   4'd4                        ), // 参数：需要转换的通道总数 (4个)
    .AD7928_CHANNEL1_ADDR       (   3'd0                        ), // 参数：第一个通道的地址 (CH0)
    .AD7928_CHANNEL2_ADDR       (   3'd1                        ), // 参数：第二个通道的地址 (CH1)
    .AD7928_CHANNEL3_ADDR       (   3'd2                        ), // 参数：第三个通道的地址 (CH2)
    .AD7928_CHANNEL4_ADDR       (   3'd5                        ), // 参数：第四个通道的地址 (CH5)
    .AD7928_CHANNEL5_ADDR       (   3'd4                        ), // (未使用)
    .AD7928_CHANNEL6_ADDR       (   3'd5                        ), // (未使用)
    .AD7928_CHANNEL7_ADDR       (   3'd6                        ), // (未使用)
    .AD7928_CHANNEL8_ADDR       (   3'd7                        )  // (未使用)
)ad7928_driver_hp(
    .sys_clk_i                  (   sys_clk_i                   ),
    .sys_rst_n_i                (   sys_rst_n_i                 ),
    // 用户接口
    .ad7928_convert_en_i        (   ad7928_convert_en           ), // 输入：转换使能信号
    .ad7928_convert_ack_o       (   ad7928_convert_ack          ), // 输出：转换完成应答
    .ad7928_value0_o            (   adc_channel_u               ), // 输出：通道1(CH0)的转换结果 -> U相
    .ad7928_value1_o            (   adc_channel_v               ), // 输出：通道2(CH1)的转换结果 -> V相
    .ad7928_value2_o            (   adc_channel_w               ), // 输出：通道3(CH2)的转换结果 -> W相
    .ad7928_value3_o            (   adc_channel_voltage         ), // 输出：通道4(CH5)的转换结果 -> 电压
    .ad7928_value4_o            (                               ), // (未使用)
    .ad7928_value5_o            (                               ), // (未使用)
    .ad7928_value6_o            (                               ), // (未使用)
    .ad7928_value7_o            (                               ), // (未使用)
    // 物理引脚接口
    .ad7928_cs_pin_o            (   ad7928_cs_pin_o             ), // 输出：片选
    .ad7928_sclk_pin_o          (   ad7928_sclk_pin_o           ), // 输出：时钟
    .ad7928_mosi_pin_o          (   ad7928_mosi_pin_o           ), // 输出：数据到ADC
    .ad7928_miso_pin_i          (   ad7928_miso_pin_i           )  // 输入：数据从ADC
);

endmodule
