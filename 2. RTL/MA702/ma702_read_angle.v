`timescale 1ns / 1ps

/**
 * @module ma702_read_angle
 * @brief MA702 角度传感器专用“读角度”模块
 * @details
 * - 封装了 spi_master_ma702 模块，专用于执行“读角度”操作。
 * - 根据 MA702 数据手册，读角度操作在 MOSI 上发送 0x0000 。
 * - 提供一个简单的“开始读取”接口。
 * - 在读取完成后，提供一个“数据准备好”的脉冲信号。
 */
module ma702_read_angle (
    // --- 系统接口 ---
    input wire clk,             // 系统时钟 (50MHz)
    input wire rst_n,           // 异步复位 (低电平有效)
    
    // --- 控制与状态接口 ---
    input wire start_read,      // 启动一次角度读取 (脉冲)
    output reg angle_data_rdy,  // 角度数r据准备好 (脉冲)
    output wire spi_busy,       // SPI 传输中标志 (来自底层模块)
    output reg [15:0] angle_data_out, // 读取到的16位角度数据
    
    // --- SPI 物理接口 (透传) ---
    output wire sclk,           // SPI 时钟
    output wire cs_n,           // SPI 片选
    output wire mosi,           // SPI 主机输出
    input wire miso             // SPI 主机输入
);

    // --- 内部信号 ---
    reg  [1:0]   state;          // 状态机
    localparam S_IDLE      = 2'd0; // 空闲
    localparam S_START_SPI = 2'd1; // 启动 SPI Master
    localparam S_WAIT_SPI  = 2'd2; // 等待 SPI Master 完成
    localparam S_DONE      = 2'd3; // 锁存数据并发出 Rdy 脉冲

    // --- 连接底层 SPI Master 模块 ---
    reg  master_start_transfer;   // 传递给 SPI Master 的启动信号
    wire master_busy;
    wire master_transfer_done;
    wire [15:0] master_miso_data_out;
    
    // 读角度命令：根据 MA702 数据手册，MOSI 始终为 0x0000 [cite: 492]
    localparam CMD_READ_ANGLE = 16'h0000;

    // 实例化底层的 SPI Master 模块
    spi_master_ma702 u_spi_master (
        .clk(clk),
        .rst_n(rst_n),
        
        // 控制接口
        .start_transfer(master_start_transfer),
        .mosi_data_in(CMD_READ_ANGLE), // 硬连线到“读角度”命令
        
        // 状态输出
        .busy(master_busy),
        .transfer_done(master_transfer_done),
        .miso_data_out(master_miso_data_out),
        
        // SPI 物理接口
        .sclk(sclk),
        .cs_n(cs_n),
        .mosi(mosi),
        .miso(miso)
    );

    // 将底层 busy 信号透传出去
    assign spi_busy = master_busy;

    // --- 状态机逻辑 ---
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // --- 复位逻辑 ---
            state <= S_IDLE;
            master_start_transfer <= 1'b0;
            angle_data_rdy <= 1'b0;
            angle_data_out <= 16'd0;
        end else begin
            // 默认清除脉冲信号
            angle_data_rdy <= 1'b0;
            master_start_transfer <= 1'b0; // 默认清除 master 启动脉冲

            case (state)
                S_IDLE: begin
                    // 等待外部的“开始读取”命令，并确保 SPI Master 当前是空闲的
                    if (start_read && !master_busy) begin
                        state <= S_START_SPI;
                    end
                end
                
                S_START_SPI: begin
                    // 向底层的 SPI Master 发出一个周期的启动脉冲
                    master_start_transfer <= 1'b1;
                    state <= S_WAIT_SPI;
                end
                
                S_WAIT_SPI: begin
                    // 等待底层 SPI Master 发回“传输完成”脉冲
                    if (master_transfer_done) begin
                        // 锁存从 MISO 接收到的角度数据
                        angle_data_out <= master_miso_data_out;
                        state <= S_DONE;
                    end
                end
                
                S_DONE: begin
                    // 发出“数据准备好”脉冲
                    angle_data_rdy <= 1'b1;
                    state <= S_IDLE;
                end
                
                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule