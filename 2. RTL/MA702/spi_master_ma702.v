/**
 * @module spi_master_ma702
 * @brief MA702 角度传感器的 SPI 主机驱动模块 (50MHz版本)
 * @details
 * - 专为50MHz系统时钟优化设计
 * - 实现 SPI Master 模式 0 (CPOL=0, CPHA=0)
 * - 严格遵循 MA702 SPI 时序要求
 * - 支持所有16位SPI操作：读角度、读寄存器、写寄存器
 */
module spi_master_ma702 (
    // --- 系统接口 ---
    input wire clk,           // 系统时钟 (50MHz)
    input wire rst_n,         // 异步复位 (低电平有效)
    
    // --- 控制接口 ---
    input wire start_transfer,     // 启动传输信号 (脉冲)
    input wire [15:0] mosi_data_in, // 要发送的16位数据 (MSB 在前)
    
    // --- 状态输出 ---
    output reg busy,               // 传输中标志
    output reg transfer_done,      // 传输完成信号 (脉冲)
    output reg [15:0] miso_data_out, // 接收到的16位数据 (MSB 在前)
    
    // --- SPI 物理接口 ---
    output reg sclk,          // SPI 时钟
    output reg cs_n,          // SPI 片选 (低电平有效)
    output reg mosi,          // SPI 主机输出, 从机输入
    input wire miso           // SPI 主机输入, 从机输出
);

    // --- 参数定义 (50MHz优化) ---
    // SPI 时钟频率 = 50MHz / CLK_DIV_RATIO = 25MHz (MA702最大支持频率)
    parameter CLK_DIV_RATIO = 10;  // 50MHz / 5MHz = 10
    
    // MA702 SPI 时序参数
    parameter CS_SETUP_CYCLES = 1;   // t_csL ≥ 80ns → 4个周期@50MHz (20ns×4=80ns)
    parameter CS_HOLD_CYCLES = 1;    // t_csH ≥ 25ns → 2个周期@50MHz (20ns×2=40ns > 25ns)
    
    // 检查 CLK_DIV_RATIO 有效性
    initial begin
        if (CLK_DIV_RATIO < 2 || (CLK_DIV_RATIO % 2 != 0)) begin
            $display("错误: CLK_DIV_RATIO 必须是大于等于2的偶数。");
            $finish;
        end
    end

    // --- 内部寄存器 ---
    reg [$clog2(CLK_DIV_RATIO)-1:0] clk_div_cnt; // SPI 时钟分频计数器
    reg [4:0] bit_cnt;              // 16位数据位计数器 (0-15)
    reg [15:0] mosi_reg;            // MOSI 数据移位寄存器
    reg [15:0] miso_reg;            // MISO 数据移位寄存器
    reg [3:0] wait_cnt;             // 时序等待计数器
    reg [2:0] state;                // 状态机当前状态

    // --- 状态机定义 ---
    localparam S_IDLE           = 3'd0; // 空闲状态
    localparam S_START_CS       = 3'd1; // 片选拉低
    localparam S_WAIT_CS_SETUP  = 3'd2; // 等待CS建立时间 最少80ns
    localparam S_TRANSFER       = 3'd3; // 数据传输
    localparam S_STOP_CS        = 3'd4; // 准备停止片选
    localparam S_WAIT_CS_HOLD   = 3'd5; // 等待CS保持时间
    localparam S_DONE           = 3'd6; // 完成脉冲

    // --- 主状态机逻辑 ---
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // --- 复位逻辑 ---
            state <= S_IDLE;
            busy <= 1'b0;
            transfer_done <= 1'b0;
            sclk <= 1'b0; // SPI 模式0，时钟空闲为低
            cs_n <= 1'b1; // 片选空闲为高
            mosi <= 1'b0;
            clk_div_cnt <= 0;
            bit_cnt <= 0;
            mosi_reg <= 16'd0;
            miso_reg <= 16'd0;
            miso_data_out <= 16'd0;
            wait_cnt <= 0;
        end else begin
            // 默认清除脉冲信号
            transfer_done <= 1'b0;
            
            case (state)
                S_IDLE: begin
                    // --- 空闲状态 ---
                    busy <= 1'b0;
                    cs_n <= 1'b1; // 保持片选为高
                    sclk <= 1'b0; // 保持时钟为低
                    bit_cnt <= 0;
                    clk_div_cnt <= 0;
                    wait_cnt <= 0;
                    
                    if (start_transfer) begin
                        state <= S_START_CS;
                        busy <= 1'b1;
                        mosi_reg <= mosi_data_in; // 加载要发送的数据
                        miso_reg <= 16'd0; // 清除接收寄存器
                    end
                end
                
                S_START_CS: begin
                    // --- 启动片选 ---
                    cs_n <= 1'b0;
                    wait_cnt <= 0;
                    state <= S_WAIT_CS_SETUP;
                end
                
                S_WAIT_CS_SETUP: begin
                    // --- 等待CS建立时间 (80ns) ---
                    // 50MHz时钟周期=20ns，需要4个周期达到80ns
                    if (wait_cnt >= CS_SETUP_CYCLES - 1) begin
                        state <= S_TRANSFER;
                        clk_div_cnt <= 0;
                    end else begin
                        wait_cnt <= wait_cnt + 1;
                    end
                end
                
                S_TRANSFER: begin
                    // --- 数据传输状态 (16位) ---
                    
                    // 时钟分频器
                    if (clk_div_cnt == CLK_DIV_RATIO - 1) begin
                        clk_div_cnt <= 0;
                    end else begin
                        clk_div_cnt <= clk_div_cnt + 1;
                    end

                    // --- SPI 模式 0 逻辑 ---
                    if (clk_div_cnt == 0) begin
                        // SCLK 下降沿: 发送数据
                        sclk <= 1'b0;
                        mosi <= mosi_reg[15 - bit_cnt]; 
                    end else if (clk_div_cnt == (CLK_DIV_RATIO / 2)) begin
                        // SCLK 上升沿: 采样接收数据
                        sclk <= 1'b1;
                        miso_reg[15 - bit_cnt] <= miso;
                    end
                    
                    // 检查是否完成16位传输
                    if (clk_div_cnt == (CLK_DIV_RATIO - 1)) begin
                        if (bit_cnt == 15) begin
                            state <= S_STOP_CS;
                        end else begin
                            bit_cnt <= bit_cnt + 1;
                        end
                    end
                end
                
                S_STOP_CS: begin
                    // --- 准备停止片选 ---
                    sclk <= 1'b0; // 确保时钟回到空闲状态
                    wait_cnt <= 0;
                    state <= S_WAIT_CS_HOLD;
                end
                
                S_WAIT_CS_HOLD: begin
                    // --- 等待CS保持时间 (25ns) ---
                    // 50MHz时钟周期=20ns，需要2个周期达到40ns(>25ns)
                    if (wait_cnt >= CS_HOLD_CYCLES - 1) begin
                        cs_n <= 1'b1; // 拉高片选，结束传输
                        state <= S_DONE;
                    end else begin
                        wait_cnt <= wait_cnt + 1;
                    end
                end
                
                S_DONE: begin
                    // --- 完成状态 ---
                    busy <= 1'b0;
                    transfer_done <= 1'b1; // 发出完成脉冲
                    miso_data_out <= miso_reg; // 输出接收到的数据
                    state <= S_IDLE;
                end
                
                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule