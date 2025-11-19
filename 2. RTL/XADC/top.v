`timescale 1ns / 1ps

module top (
    input  wire clk_50M,        // 板载 50MHz 晶振
    input  wire reset,          // 板载复位按键 (高有效)
    
    // 模拟输入物理管脚
    input  wire vp_in,
    input  wire vn_in,
    input  wire vauxp2,
    input  wire vauxn2
);

    //================================================================
    // 信号声明
    //================================================================
    wire clk_100MHz;
    wire locked;
    reg  rst_n; // 内部同步复位 (低有效)
    
    // 采集模块输出接口
    wire [11:0] adc_data_vp;
    wire [11:0] adc_data_ch2;
    wire        adc_valid;

    //================================================================
    // 时钟与复位管理
    //================================================================
    clk_wiz_0 clk_gen (
        .clk_in1(clk_50M),
        .clk_100MHz(clk_100MHz),
        .reset(reset),
        .locked(locked)
    );

    // 复位同步逻辑：将外部异步复位同步到 100MHz 时钟域
    always @(posedge clk_100MHz) begin
        if (reset || !locked) 
            rst_n <= 1'b0;
        else 
            rst_n <= 1'b1;
    end

    //================================================================
    // 模块实例化：XADC 专用采集驱动
    //================================================================
    xadc_driver u_xadc_driver (
        .clk        (clk_100MHz),   // xadc驱动时钟
        .rst_n      (rst_n),
        
        // 模拟接口
        .vp_in      (vp_in),
        .vn_in      (vn_in),
        .vauxp2     (vauxp2),
        .vauxn2     (vauxn2),
        
        // 数据输出
        .vp_vn_data (adc_data_vp),
        .ch2_data   (adc_data_ch2),
        .data_valid (adc_valid)
    );

    //================================================================
    // 数据处理或应用逻辑 (示例)
    //================================================================


    //================================================================
    // ILA 调试探针
    //================================================================
    // 观察 100MHz 时钟域下的采集结果
    ila_0 u_ila (
        .clk(clk_50M),
        
        .probe0(adc_data_vp),   // [11:0] VP/VN 电压数据
        .probe1(adc_data_ch2),  // [11:0] VAUX2 电压数据
        .probe2(adc_valid),     // [0:0]  数据更新标志
        .probe3(rst_n)          // [0:0]  复位状态
    );

endmodule