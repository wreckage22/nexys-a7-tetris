## =========================================================================
## ⚡ Device Configuration Voltage Settings (Nexys A7 / Artix-7)
## =========================================================================
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

## =========================================================================
## 🕒 System Clock (100 MHz crystal oscillator)
## =========================================================================
set_property -dict { PACKAGE_PIN E3 IOSTANDARD LVCMOS33 } [get_ports { clk_100MHz }];
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_100MHz }];

## =========================================================================
## 🔘 Physical Buttons & Controls
## =========================================================================
## Reset Button (CPU_RESET - Active Low pin on Nexys A7)
set_property -dict { PACKAGE_PIN C12 IOSTANDARD LVCMOS33 } [get_ports { reset }];

## Directional Push Buttons [3:0]
set_property -dict { PACKAGE_PIN M18 IOSTANDARD LVCMOS33 } [get_ports { push_buttons[3] }]; # UP
set_property -dict { PACKAGE_PIN P18 IOSTANDARD LVCMOS33 } [get_ports { push_buttons[2] }]; # DOWN
set_property -dict { PACKAGE_PIN P17 IOSTANDARD LVCMOS33 } [get_ports { push_buttons[1] }]; # LEFT
set_property -dict { PACKAGE_PIN M17 IOSTANDARD LVCMOS33 } [get_ports { push_buttons[0] }]; # RIGHT

## =========================================================================
## 📺 Physical VGA Monitor Port Outputs
## =========================================================================
## Sync Pulses
set_property -dict { PACKAGE_PIN B11 IOSTANDARD LVCMOS33 } [get_ports { hsync }];
set_property -dict { PACKAGE_PIN B12 IOSTANDARD LVCMOS33 } [get_ports { vsync }];

## Red Channel [3:0]
set_property -dict { PACKAGE_PIN A3 IOSTANDARD LVCMOS33 } [get_ports { vga_red[0] }];
set_property -dict { PACKAGE_PIN B4 IOSTANDARD LVCMOS33 } [get_ports { vga_red[1] }];
set_property -dict { PACKAGE_PIN C5 IOSTANDARD LVCMOS33 } [get_ports { vga_red[2] }];
set_property -dict { PACKAGE_PIN A4 IOSTANDARD LVCMOS33 } [get_ports { vga_red[3] }];

## Green Channel [3:0]
set_property -dict { PACKAGE_PIN C6 IOSTANDARD LVCMOS33 } [get_ports { vga_green[0] }];
set_property -dict { PACKAGE_PIN A5 IOSTANDARD LVCMOS33 } [get_ports { vga_green[1] }];
set_property -dict { PACKAGE_PIN B6 IOSTANDARD LVCMOS33 } [get_ports { vga_green[2] }];
set_property -dict { PACKAGE_PIN A6 IOSTANDARD LVCMOS33 } [get_ports { vga_green[3] }];

## Blue Channel [3:0]
set_property -dict { PACKAGE_PIN B7 IOSTANDARD LVCMOS33 } [get_ports { vga_blue[0] }];
set_property -dict { PACKAGE_PIN C7 IOSTANDARD LVCMOS33 } [get_ports { vga_blue[1] }];
set_property -dict { PACKAGE_PIN D7 IOSTANDARD LVCMOS33 } [get_ports { vga_blue[2] }];
set_property -dict { PACKAGE_PIN D8 IOSTANDARD LVCMOS33 } [get_ports { vga_blue[3] }];

## =========================================================================
## ⏳ Asynchronous Clock Domain Crossing (100 MHz System <-> 25.175 MHz VGA)
## =========================================================================
set_clock_groups -asynchronous -group [get_clocks -of_objects [get_pins -hierarchical -filter {NAME =~ */clk_wiz_0/clk_out1}]] -group [get_clocks -of_objects [get_pins -hierarchical -filter {NAME =~ */clk_wiz_0/clk_out2}]]
## =========================================================================
## ⚙️ Rule Overrides
## =========================================================================
set_property SEVERITY {Warning} [get_drc_checks LUTLP-1]