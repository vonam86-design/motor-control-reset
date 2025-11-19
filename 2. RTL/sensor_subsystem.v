`timescale 1ns / 1ps

module sensor_subsystem (
    input  wire             sys_clk_i,
    input  wire             sys_rst_n_i,

    // --- 控制接口 ---
    input  wire             adc_calib_en_i,      // 开启校准
    output reg              adc_calib_done_o,    // 校准完成

    // --- FOC 数据接口 (输出给 Top) ---
    output wire signed [31:0] Ia_o,
    output wire signed [31:0] Ib_o,
    output wire signed [31:0] Ic_o,
    output wire [15:0]        voltage_o,
    output wire [31:0]        motor_angle_o,     // 机械角度
    output wire signed [31:0] motor_speed_o,     // 机械转速

    // --- 硬件物理接口 ---
    input  wire             xadc_vp_in,
    input  wire             xadc_vn_in,
    input  wire             xadc_vauxp2,
    input  wire             xadc_vauxn2,
    output wire             ma702_cs_o,
    output wire             ma702_sclk_o,
    output wire             ma702_mosi_o,
    input  wire             ma702_miso_i,

    output wire             adc_valid
);

    // --------------------------------------------------------
    // 1. XADC 驱动与校准
    // --------------------------------------------------------
    wire [11:0] raw_adc_ia;
    wire [11:0] raw_adc_ib;
  
    
    // 实例化 XADC 驱动
    xadc_driver u_xadc (
        .clk(sys_clk_i), 
        .rst_n(sys_rst_n_i),
        .vp_in(xadc_vp_in), 
        .vn_in(xadc_vn_in),
        .vauxp2(xadc_vauxp2), 
        .vauxn2(xadc_vauxn2),
        .vp_vn_data(raw_adc_ia), 
        .ch2_data(raw_adc_ib),
        .data_valid(adc_valid)
    );

    // 校准逻辑
    reg [31:0] sum_ia, sum_ib;
    reg [11:0] offset_ia, offset_ib;
    reg [10:0] calib_cnt;

    always @(posedge sys_clk_i or negedge sys_rst_n_i) begin
        if (!sys_rst_n_i) begin
            sum_ia <= 0; sum_ib <= 0;
            offset_ia <= 2048; offset_ib <= 2048;
            calib_cnt <= 0; adc_calib_done_o <= 0;
        end else if (adc_calib_en_i) begin
            if (adc_valid && calib_cnt < 1024) begin
                sum_ia <= sum_ia + raw_adc_ia;
                sum_ib <= sum_ib + raw_adc_ib;
                calib_cnt <= calib_cnt + 1;
            end else if (calib_cnt == 1024) begin
                offset_ia <= sum_ia[21:10];
                offset_ib <= sum_ib[21:10];
                adc_calib_done_o <= 1;
            end
        end else begin
            calib_cnt <= 0; sum_ia <= 0; sum_ib <= 0; adc_calib_done_o <= 0;
        end
    end

    // 电流计算 (去零偏 -> 扩展为32位)
    // 注意：此处未乘物理系数，如需安培值请在此处乘 K
    assign Ia_o = $signed({20'd0, raw_adc_ia}) - $signed({20'd0, offset_ia});
    assign Ib_o = $signed({20'd0, raw_adc_ib}) - $signed({20'd0, offset_ib});
    assign Ic_o = 0 - Ia_o - Ib_o;
    assign voltage_o = 16'd2400; // 模拟电压 24V

    // --------------------------------------------------------
    // 2. MA702 驱动
    // --------------------------------------------------------
    wire [15:0] raw_angle_16;
    wire angle_rdy, spi_busy;
    
    ma702_read_angle u_ma702 (
        .clk(sys_clk_i), 
        .rst_n(sys_rst_n_i),
        .start_read(~spi_busy), // 空闲即读
        .angle_data_rdy(angle_rdy), 
        .spi_busy(spi_busy),
        .angle_data_out(raw_angle_16),
        .sclk(ma702_sclk_o), 
        .cs_n(ma702_cs_o),
        .mosi(ma702_mosi_o), 
        .miso(ma702_miso_i)
    );

    assign motor_angle_o = {raw_angle_16, 16'b0}; // 扩展到32位

    // --------------------------------------------------------
    // 3. 速度估算 (使用之前提供的 speed_estimator)
    // --------------------------------------------------------
    speed_estimator u_speed_est (
        .clk(sys_clk_i), 
        .rst_n(sys_rst_n_i),
        .calc_en_i(angle_rdy),         // 每次读到新角度触发一次计算
        .current_angle_i(motor_angle_o),
        .speed_o(motor_speed_o)
    );

endmodule