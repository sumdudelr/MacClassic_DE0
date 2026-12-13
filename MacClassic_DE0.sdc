# Base clock: Terasic/Altera DE0 50 MHz oscillator
create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]

derive_pll_clocks
derive_clock_uncertainty

# Asynchronous board I/O
set_false_path -from [get_ports {BUTTON[*] SW[*]}]
set_false_path -to   [get_ports {LEDG[*] VGA_R[*] VGA_G[*] VGA_B[*] VGA_HS VGA_VS}]
set_false_path -from [get_ports {UART_RXD}]
set_false_path -to   [get_ports {UART_TXD}]

# TODO (Phase 3/4): Add constraints or false paths for PS/2 and SD card SPI I/O,
# and SDRAM output/input timing constraints relative to DRAM_CLK once pinout is added.
