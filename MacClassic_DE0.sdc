# Base clock: Terasic/Altera DE0 50 MHz oscillator
create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]

derive_pll_clocks
derive_clock_uncertainty

# Asynchronous board I/O
set_false_path -from [get_ports {BUTTON[*] SW[*]}]
set_false_path -to   [get_ports {LEDG[*] VGA_R[*] VGA_G[*] VGA_B[*] VGA_HS VGA_VS}]
set_false_path -from [get_ports {UART_RXD}]
set_false_path -to   [get_ports {UART_TXD}]

# SDRAM clock forwarded through the DDR output; datain_h=0 and datain_l=1
# make DRAM_CLK rising on the falling edge of clk_mem.
create_generated_clock -name SDRAM_CLK \
	-source [get_pins {sdram:sdram|sdramclk_ddr|outclock}] \
	-divide_by 1 -invert [get_ports {DRAM_CLK}]

# IS42S16400J-6TL timing limits. Initial constraints assume zero board-level
# clock/data skew; replace with DE0 routing delays when available.
set sdram_output_ports [get_ports {DRAM_ADDR[*] DRAM_BA_0 DRAM_BA_1 \
	DRAM_CS_N DRAM_WE_N DRAM_RAS_N DRAM_CAS_N DRAM_UDQM DRAM_LDQM DRAM_DQ[*]}]
set_output_delay -clock [get_clocks {SDRAM_CLK}] -max  1.500 $sdram_output_ports
set_output_delay -clock [get_clocks {SDRAM_CLK}] -min -0.800 $sdram_output_ports

set_input_delay -clock [get_clocks {SDRAM_CLK}] -max 5.400 [get_ports {DRAM_DQ[*]}]
set_input_delay -clock [get_clocks {SDRAM_CLK}] -min 2.500 [get_ports {DRAM_DQ[*]}]

# TODO: Add constraints or false paths for PS/2 and SD card SPI I/O.
