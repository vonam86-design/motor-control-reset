`timescale 1ns / 1ps

/**
 * @module ma702_debug_uart
 * @brief MA702 调试模块，通过 UART 自动上报 ASCII 格式的角度数据
 * @details
 * - 顶层模块，集成 ma702_read_angle 和 uart_bytes_tx。
 * - 自动定时（约100ms）触发一次角度读取。
 * - 将读取到的16位角度（如 16'h1230）转换为4字节的 ASCII 字符串 "1230"。
 * - 再拼接2字节的换行符 CR (0x0D) + LF (0x0A)。
 * - 共发送 6 个字节，通过 UART 发送出去。
 * - UART 波特率固定为 115200。
 */
module ma702_debug_uart #(
    parameter CLK_FRE             = 50_000_000,           // 50MHz 系统时钟
    parameter UART_BPS            = 115_200,            // UART 波特率
    // 【修改】: 4字节 (HEX ASCII) + 2字节 (CR+LF) = 6 字节
    parameter UART_PAYLOAD_BYTES  = 6,                    
    parameter READ_INTERVAL_CLKS  = 24'd5_000_000         // 5,000,000 周期 ≈ 100ms @ 50MHz
)
(
    // --- 系统接口 ---
    input wire sys_clk,
    input wire sys_rst_n,
    
    // --- SPI 物理接口 (连接 MA702 芯片) ---
    output wire sclk,
    output wire cs_n,
    output wire mosi,
    input wire miso,
    
    // --- UART 物理接口 (连接 UART-USB 芯片) ---
    output wire uart_txd
);

    // --- 状态机定义 ---
    localparam [2:0] S_IDLE           = 3'd0; // 空闲 & 等待定时器
    localparam [2:0] S_START_READ     = 3'd1; // 触发角度读取
    localparam [2:0] S_WAIT_READ_DONE = 3'd2; // 等待角度数据
    localparam [2:0] S_START_UART     = 3'd3; // 触发 UART 发送
    localparam [2:0] S_WAIT_UART_DONE = 3'd4; // 等待 UART 发送完成

    reg [2:0] state;

    // --- 内部信号 ---
    reg [23:0] timer_cnt;          // 定时器
    wire       timer_done;         // 定时器_完成 标志
    
    reg        angle_read_start;   // 角度读取_启动 脉冲
    wire       angle_data_rdy;     // 角度数据_准备好 脉冲
    wire [15:0] angle_data_from_spi; // 从 SPI 读回的角度
    wire       spi_is_busy;
    
    reg        uart_tx_start;      // UART 发送_启动 脉冲
    // 【修改】: 6 字节 * 8 位 = 48 位
    wire [(UART_PAYLOAD_BYTES * 8 - 1):0] uart_data_payload;  
    wire       uart_tx_done;       // UART 发送_完成 脉冲
    
    reg [15:0] angle_reg;          // 寄存从 SPI 读回的角度

    // --- 1. 定时器 ---
    // (逻辑无变化)
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n)
            timer_cnt <= 0;
        else if (state != S_IDLE) // 如果FSM在忙，复位定时器
            timer_cnt <= 0;
        else if (timer_cnt == READ_INTERVAL_CLKS - 1)
            timer_cnt <= 0; // 计时完成，复位
        else
            timer_cnt <= timer_cnt + 1'b1;
    end
    
    assign timer_done = (timer_cnt == READ_INTERVAL_CLKS - 1);

    // --- 2. 状态机 (协调 读角度 和 发UART) ---
    // (逻辑无变化, 依然是 5 状态)
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            state <= S_IDLE;
            angle_read_start <= 1'b0;
            uart_tx_start    <= 1'b0;
            angle_reg        <= 16'd0;
        end else begin
            // 默认清除脉冲信号
            angle_read_start <= 1'b0;
            uart_tx_start    <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (timer_done && !spi_is_busy) begin
                        state <= S_START_READ;
                    end
                end
                
                S_START_READ: begin
                    angle_read_start <= 1'b1;
                    state <= S_WAIT_READ_DONE;
                end

                S_WAIT_READ_DONE: begin
                    if (angle_data_rdy) begin
                        angle_reg <= angle_data_from_spi; // 锁存角度数据
                        state <= S_START_UART;
                    end
                end
                
                S_START_UART: begin
                    uart_tx_start <= 1'b1;
                    state <= S_WAIT_UART_DONE;
                end
                
                S_WAIT_UART_DONE: begin
                    if (uart_tx_done) begin
                        state <= S_IDLE; // 任务完成，返回 IDLE
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

    // --- 3. 实例化 MA702 读角度模块 ---
    // (逻辑无变化)
    ma702_read_angle u_ma702_read_angle (
        .clk              (sys_clk),
        .rst_n            (sys_rst_n),
        .start_read       (angle_read_start),
        .angle_data_rdy   (angle_data_rdy),
        .spi_busy         (spi_is_busy),
        .angle_data_out   (angle_data_from_spi),
        .sclk             (sclk),
        .cs_n             (cs_n),
        .mosi             (mosi),
        .miso             (miso)
    );

    // --- 4.  二进制半字节 转 十六进制 ASCII 字符 的辅助函数 ---
    function [7:0] bin_to_hex_ascii (input [3:0] nibble);
        begin
            if (nibble <= 4'd9)
                bin_to_hex_ascii = nibble + 8'h30; // 字符 '0' - '9'
            else
                bin_to_hex_ascii = nibble - 10 + 8'h41; // 字符 'A' - 'F'
        end
    endfunction

    // --- 5. 【修改】 准备 UART 数据包 (6 字节) ---
    // 你的 uart_bytes_tx 模块先发低字节 (uart_bytes_data[7:0])
    // 我们希望串口助手先收到 '1'，再收到 '2'，...
    // 所以 uart_data_payload[7:0] 应该是 '1' (即最高半字节)
    
    localparam ASCII_CR = 8'h0D; // Carriage Return ('\r')
    localparam ASCII_LF = 8'h0A; // Line Feed ('\n')
    
    // 使用拼接操作符 { } 构造48位的数据包
    // {Byte 5 (最后发), Byte 4, Byte 3, Byte 2, Byte 1, Byte 0 (最先发)}
    assign uart_data_payload = {
        ASCII_LF,                               // Byte 5: LF (换行)
        ASCII_CR,                               // Byte 4: CR (回车)
        bin_to_hex_ascii(angle_reg[ 3: 0]),      // Byte 3: ASCII for 4'h0
        bin_to_hex_ascii(angle_reg[ 7: 4]),      // Byte 2: ASCII for 4'h3
        bin_to_hex_ascii(angle_reg[11: 8]),      // Byte 1: ASCII for 4'h2
        bin_to_hex_ascii(angle_reg[15:12])      // Byte 0: ASCII for 4'h1
    };
    // 示例：如果 angle_reg = 16'h1230,
    // Byte 0 = bin_to_hex_ascii(4'h1) = 8'h31 ('1')
    // Byte 1 = bin_to_hex_ascii(4'h2) = 8'h32 ('2')
    // Byte 2 = bin_to_hex_ascii(4'h3) = 8'h33 ('3')
    // Byte 3 = bin_to_hex_ascii(4'h0) = 8'h30 ('0')
    // ...
    // UART 将按 '1', '2', '3', '0', '\r', '\n' 的顺序发送

    // --- 6. 实例化 UART 多字节发送模块 ---
    uart_bytes_tx #(
        .BYTES      (UART_PAYLOAD_BYTES), // 【修改】: 6 字节
        .BPS        (UART_BPS),           // 115200
        .CLK_FRE    (CLK_FRE)             // 50_000_000
    )
    u_uart_bytes_tx (
        .sys_clk          (sys_clk),
        .sys_rst_n        (sys_rst_n),
        .uart_bytes_data  (uart_data_payload), // 48位数据包
        .uart_bytes_en    (uart_tx_start),     // FSM控制
        .uart_bytes_done  (uart_tx_done),      // FSM读取
        .uart_txd         (uart_txd)
    );

endmodule