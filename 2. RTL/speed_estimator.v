`timescale 1ns / 1ps

module speed_estimator(
    input wire              clk,            // 系统时钟
    input wire              rst_n,          // 复位
    input wire              calc_en_i,      // 计算触发信号 (通常接 sensor_valid 或 FOC 周期信号)
    
    input wire [31:0]       current_angle_i,// 当前机械角度 (0 ~ 2^32-1)
    output reg signed [31:0] speed_o        // 输出速度 (单位: 角度变化量/采样周期)
);

    reg [31:0] prev_angle;
    reg signed [31:0] raw_diff;
    
    // 滤波器参数 (位移量)。数值越大，滤波越强，滞后越大。
    // 4 = 1/16 权重, 5 = 1/32 权重
    localparam FILTER_SHIFT = 4; 
    
    reg signed [31:0] speed_filtered;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_angle <= 0;
            speed_filtered <= 0;
            speed_o <= 0;
            raw_diff <= 0;
        end else if (calc_en_i) begin
            // 1. 计算原始角度差 (利用补码特性自动处理过零点)
            // 假设角度是满量程 32位 (0 ~ 0xFFFFFFFF 对应 0~360度)
            // 例子: 当前 10, 上次 0xFFFFFFF0 (-16). 10 - (-16) = 26. 正确。
            raw_diff <= current_angle_i - prev_angle;

            // 2. 保存当前角度供下次使用
            prev_angle <= current_angle_i;

            // 3. 低通滤波 (一阶 IIR 滤波器)
            // New_Filtered = Old_Filtered * (1-k) + New_Raw * k
            // 为了FPGA效率，使用移位实现: Y = Y + (X - Y) >> N
            speed_filtered <= speed_filtered + ((raw_diff - speed_filtered) >>> FILTER_SHIFT);

            // 4. 输出
            speed_o <= speed_filtered;
        end
    end

endmodule