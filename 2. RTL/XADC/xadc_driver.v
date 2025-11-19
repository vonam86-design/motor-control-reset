`timescale 1ns / 1ps

module xadc_driver (
    input  wire        clk,            // DRP时钟 (通常为100MHz)
    input  wire        rst_n,          // 低电平复位
    
    // 物理模拟输入接口
    input  wire        vp_in,          // 专用模拟输入 P
    input  wire        vn_in,          // 专用模拟输入 N
    input  wire        vauxp2,         // 辅助通道 2 P
    input  wire        vauxn2,         // 辅助通道 2 N
    
    // 采集数据输出接口
    output reg [11:0]  vp_vn_data,     // VP/VN 采集数据
    output reg [11:0]  ch2_data,       // 通道2 采集数据
    output reg         data_valid      // 数据更新指示脉冲
);

    //================================================================
    // 内部信号声明
    //================================================================
    reg  [6:0]  daddr_in;
    reg         den_in;
    wire [15:0] do_out;
    wire        drdy_out;
    wire        busy_out;
    wire        eoc_out;
    wire        eos_out;
    wire [4:0]  channel_out;
    wire [15:0] alarm_out;
    
    // 固定信号
    wire [15:0] di_in = 16'b0;
    wire        dwe_in = 1'b0;

    // 状态机定义
    reg [2:0] state;
    localparam IDLE           = 3'd0;
    localparam SET_ADDR_VP    = 3'd1;
    localparam WAIT_DRDY_VP   = 3'd2;
    localparam LATCH_DATA_VP  = 3'd3;
    localparam SET_ADDR_CH2   = 3'd4;
    localparam WAIT_DRDY_CH2  = 3'd5;
    localparam LATCH_DATA_CH2 = 3'd6;

    // 地址定义
    localparam ADDR_VP_VN = 7'h03;
    localparam ADDR_CH2   = 7'h12;

    //================================================================
    // 状态机逻辑
    //================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            state       <= IDLE;
            daddr_in    <= 7'b0;
            den_in      <= 1'b0;
            vp_vn_data  <= 12'b0;
            ch2_data    <= 12'b0;
            data_valid  <= 1'b0;
        end else begin
            // 默认拉低 valid 信号
            data_valid <= 1'b0; 
            
            case (state)
                IDLE: begin
                    den_in <= 1'b0;
                    state  <= SET_ADDR_VP;
                end

                // --- 采集 VP/VN ---
                SET_ADDR_VP: begin
                    daddr_in <= ADDR_VP_VN;
                    den_in   <= 1'b1;
                    state    <= WAIT_DRDY_VP;
                end

                WAIT_DRDY_VP: begin
                    if (drdy_out) begin
                        state <= LATCH_DATA_VP;
                    end
                end

                LATCH_DATA_VP: begin
                    vp_vn_data <= do_out[15:4];
                    den_in <= 1'b0; // 握手后必须拉低
                    state      <= SET_ADDR_CH2;
                end

                // --- 采集 AUX CH2 ---
                SET_ADDR_CH2: begin
                    daddr_in <= ADDR_CH2;
                    den_in   <= 1'b1;
                    state    <= WAIT_DRDY_CH2;
                end

                WAIT_DRDY_CH2: begin
                    if (drdy_out) begin
                        state <= LATCH_DATA_CH2;
                    end
                end

                LATCH_DATA_CH2: begin
                    ch2_data   <= do_out[15:4];
                    den_in <= 1'b0;
                    data_valid <= 1'b1;       // 只有两路都采完才发出有效信号，也可分开发
                    state      <= SET_ADDR_VP;
                end

                default: state <= IDLE;
            endcase
        end
    end

//================================================================
// IP 核实例化
//================================================================
// XADC 实例化
xadc_wiz_0 xadc_inst (
    .di_in(di_in),              // 输入数据 (固定为0)
    .daddr_in(daddr_in),        // 动态重配置地址
    .den_in(den_in),            // 动态重配置使能
    .dwe_in(dwe_in),            // 动态重配置写使能 (固定为0)
    .drdy_out(drdy_out),        // 数据就绪
    .do_out(do_out),            // 数据输出
    .dclk_in(clk),              // DRP 时钟
    .reset_in(~rst_n),          // 复位 (低有效)
    
    .vp_in(vp_in),              // 专用模拟正输入
    .vn_in(vn_in),              // 专用模拟负输入
    
    // 辅助通道2 (保留)
    .vauxp2(vauxp2),            
    .vauxn2(vauxn2),                           
    
    .channel_out(channel_out),  // 通道指示
    .eoc_out(eoc_out),          // 转换结束
    .alarm_out(alarm_out),      // 报警输出
    .eos_out(eos_out),          // 序列结束
    .busy_out(busy_out)         // 忙指示
);

endmodule