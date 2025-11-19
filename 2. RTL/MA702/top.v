module top (
    input wire sys_clk,
    input wire sys_rst_n,

    // SPI Pin -> MA702
    output wire ma702_sclk,
    output wire ma702_cs_n,
    output wire ma702_mosi,
    input wire  ma702_miso,

    // UART Pin -> PC
    output wire uart_txd
);

    ma702_debug_uart u_debug (
        .sys_clk      (sys_clk),
        .sys_rst_n    (sys_rst_n),

        // 连接 SPI 物理引脚
        .sclk         (ma702_sclk),
        .cs_n         (ma702_cs_n),
        .mosi         (ma702_mosi),
        .miso         (ma702_miso),

        // 连接 UART 物理引脚
        .uart_txd     (uart_txd)
    );

endmodule