# Nexys A7 Hardware Tetris (MicroBlaze + AXI + Dual-Port BRAM + SystemVerilog VGA)

Hardware/software co-design implementing Tetris on a **Xilinx Artix-7 FPGA (`xc7a100tcsg324-1`, Digilent Nexys A7)**. A 32-bit **MicroBlaze** soft processor runs game physics, collision detection, 16-bit LFSR piece generation, and DAS/ARR button handling in bare-metal C, writing tile IDs over **AXI4-Lite** into **True Dual-Port Block RAM (`blk_mem_gen_0`)**, while a custom SystemVerilog **VGA controller (`vga_driver`)** continuously scans Port B to drive a `640x480 @ 60 Hz` display.

---

## Overview & Visuals

![Tetris Hardware Demo on Nexys A7](assets/tetris.gif)

### VGA Timing Layout (`assets/TetrisPixelLayout.png`)
Illustrates the active-low `h_sync` and `v_sync` pulse waveforms across **Display Time**, **Front Porch**, **Sync Pulse**, and **Back Porch / Blanking Time** implemented in [`rtl/vga_driver.sv`](rtl/vga_driver.sv):

![VGA Horizontal and Vertical Timing Layout](assets/TetrisPixelLayout.png)

---

## System Architecture

```text
                       +-----------------------------------------------------+
                       |   tetris_v2_block (Vivado 2022.1 Block Design)      |
                       |                                                     |
 clk_100MHz ---------->| clk_wiz_0 --+--> clk_out1 (100.000 MHz)             |
                       |             |      |                                |
                       |             |      +--> microblaze_0 (LMB 32 KB)    |
                       |             |      +--> axi_gpio_0 (0x4000_0000) <--- push_buttons[3:0]
                       |             |      +--> axi_bram_ctrl_0             |
                       |             |             (AXI4-Lite, 0xC000_0000)  |
                       |             |               |                       |
                       |             |         BRAM_PORTA (32b R/W @ 100 MHz)|
                       |             |               v                       |
                       |             |         blk_mem_gen_0                 |
                       |             |      (True Dual-Port RAM, 8 KB)       |
                       |             |               ^                       |
                       |             |         BRAM_PORTB_0 (32b RO @ pixclk)|
                       |             |               |                       |
                       |             +--> clk_out2_0 (25.26596 MHz actual;   |
                       |                      25.175 MHz requested)          |
                       +-----------------------------|-----------------------+
                                                     |
                       +-----------------------------v-----------------------+
                       |   vga_driver (SystemVerilog @ clk_out2_0)           |
                       |   h_count[9:0], v_count[9:0] -> ram_addr (tile<<2)  |
                       |   registered (_d) control -> 4-bit RGB + hsync/vsync|
                       +-----------------------------------------------------+
```

### Top-Level & Block Design Modules (`rtl/top_level.sv`, `rtl/tetris_v2_block.bd`)
- **`top_level`**: Instantiates `tetris_v2_block_wrapper` (`my_tetris_block`) and `vga_driver` (`my_vga_driver`), inverting external `reset` to `.reset_rtl_0(~reset)`.
- **`microblaze_0` (`microblaze:11.0`)**: 32-bit processor with `32 KB` local instruction/data LMB BRAM (`0x0000_0000`–`0x0000_7FFF`; linker script `sw/lscript.ld` places program sections in `0x50`, length `0x7FB0`, with `_STACK_SIZE = 0x400`, `_HEAP_SIZE = 0x400`).
- **`axi_bram_ctrl_0` (`axi_bram_ctrl:4.1`)**: Configured with `PROTOCOL = AXI4LITE` and `SINGLE_PORT_BRAM = 1`, mapped at `0xC000_0000` (`8 KB` range) and connected to Port A of `blk_mem_gen_0`.
- **`axi_gpio_0` (`axi_gpio:2.0`)**: Configured as `C_ALL_INPUTS = 1`, `C_GPIO_WIDTH = 4`, mapped at `0x4000_0000` (`64 KB` range) for `push_buttons[3:0]`. *(Note: `microblaze_0_axi_intc` is present at `0x4120_0000`, while `sw/main.c` polls `gpio_btns` directly.)*

---

## Key Implementation Details & Optimizations

### 1. Dual-Port BRAM Access & Frame Synchronization Behavior
- **True Dual-Port Hardware Parallelism:** `blk_mem_gen_0` (`blk_mem_gen:8.4`) is configured as `True_Dual_Port_RAM` (`32`-bit read/write width on both ports). MicroBlaze writes tile updates to **Port A** (`0xC000_0000 + tile_index * 4`) via `axi_bram_ctrl_0` at `100.0 MHz`, while `vga_driver` continuously reads **Port B** (`BRAM_PORTB_0`, read-only with `din = 32'b0`, `we = 4'b0`, `en = 1'b1`) at `pixel_clk` (`25.26596 MHz`). Because both ports are physically independent, CPU writes never stall or contend with VGA reads on the AXI bus.
- **Clocking Relationship:** Both `clk_out1` (`100.0 MHz`) and `clk_out2_0` (`25.26596 MHz`) originate from `clk_wiz_0`, and `blk_mem_gen_0` sets `Assume_Synchronous_Clk = true`.
- **No Double Buffering / No VSync Lock:** As implemented in `rtl/vga_driver.sv` and `sw/main.c`, there is **no ping-pong double buffer** and **no vertical-blank (`vsync`) interrupt/flag synchronization** gating C writes (`render_frame()` runs whenever `needs_render` is set). Instead, tearing/bus traffic is minimized by writing only modified tile addresses via shadow-buffer delta rendering.

### 2. Registered Control Pipelining for BRAM Read Latency (`rtl/vga_driver.sv`)
- Combinational geometry signals (`on_video`, `on_board`, `on_border`, `tile_col`, `tile_row`, `tile_index`) are evaluated from `h_count` and `v_count`.
- On `@(posedge clk)`, `vga_driver` registers `ram_addr` (`{20'b0, tile_index, 2'b0}` when `on_board`, else `32'b0`), `hsync`, `vsync`, and the display qualifiers `on_board_d`, `on_video_d`, and `on_border_d` (`// delayed to match the 1-cycle BRAM read latency` in `vga_driver.sv`).
- Output RGB (`vga_red`, `vga_green`, `vga_blue`) is driven combinationally from `on_video_d`, `on_border_d`, `on_board_d`, and `ram_data[3:0]`.

### 3. Shadow-Buffer Delta Rendering (`sw/main.c`)
- `playfield[20][10]` stores locked blocks (`0` = empty, `1–7` = piece ID), and `render_frame()` overlays the active `4x4` `TETROMINO_SHAPES` matrix (`current_piece`) into `final_id`.
- `shadow_buffer[20][10]` initializes every cell to `255` so the first frame flushes the full `200`-tile grid to `hardware_grid[(r * BOARD_COLS) + c]`. On every subsequent frame, only tiles where `final_id != shadow_buffer[r][c]` generate an AXI4-Lite BRAM write.

### 4. DAS/ARR Input State Machine & LFSR RNG (`sw/main.c`)
- **Debounce & Polling:** Polls `*gpio_btns` every `BUTTON_DEBOUNCE_CYCLES` (`500` loop iterations) and computes rising edges (`current_btn_state & ~prev_btn_state`).
- **DAS / ARR (`BTN_LEFT`, `BTN_RIGHT`, `BTN_DOWN`):** Triggers `1` step on initial rising edge, waits `DAS_TICKS = 1000` polling ticks while held before entering repeat mode (`*_repeating = 1`), then repeats every `ARR_TICKS = 200` ticks for Left/Right and `ARR_TICKS / 2` (`100` ticks) for Soft Drop (`BTN_DOWN`).
- **Rotation (`BTN_UP`):** Strictly rising-edge triggered (`btn_pressed & BTN_UP`) with no auto-repeat.
- **Gravity & RNG:** Increments `gravity_counter` up to `DROP_DELAY_CYCLES = 500000`, locks piece + clears full lines on downward collision, spawns next piece via a 16-bit LFSR (`seed = 0xACE1`, taps `16, 14, 13, 11`, `lfsr % 7`), and clears `playfield` on spawn collision.

---

## VGA Timing & Hardware Specifications

### VGA Controller & Board Geometry (`rtl/vga_driver.sv`)
- **Pixel Clock (`clk_wiz_0` `clk_out2_0`):** Requested `25.175 MHz`; actual MMCM output `25.26596 MHz` (`100.0 MHz` input, `MMCM_CLKFBOUT_MULT_F = 11.875`, `MMCM_CLKOUT1_DIVIDE = 47`).
- **Frame Timing (`640x480 @ 60 Hz`):**
  - Horizontal (`H_TOTAL = 800`): `H_VISIBLE = 640`, `H_F_PORCH = 16`, `H_SYNC = 96` (active low), `H_B_PORCH = 48`.
  - Vertical (`V_TOTAL = 525`): `V_VISIBLE = 480`, `V_F_PORCH = 10`, `V_SYNC = 2` (active low), `V_B_PORCH = 33`.
- **Playfield Mapping:** `10 x 20` grid (`BOARD_COLS = 10`, `BOARD_ROWS = 20`) rendered at `BLOCK_SIZE = 20` px (`200 x 400` px active board from `x = 220..419`, `y = 40..439`), framed by a `10` px white border (`BORDER_SIZE = 10`, `on_border_d`).
- **Tile Color Palette (`ram_data[3:0]`):** `4'h0` Black (`#000`), `4'h1` Cyan (`0,F,F`), `4'h2` Yellow (`F,F,0`), `4'h3` Purple (`A,0,F`), `4'h4` Orange (`F,7,0`), `4'h5` Blue (`0,0,F`), `4'h6` Green (`0,F,0`), `4'h7` Red (`F,0,0`), `default` White (`F,F,F`).

### Top-Level Nexys A7 Ports (`rtl/top_level.sv`)
- **Inputs:** `clk_100MHz`, `push_buttons[3:0]` (`[0]` Right, `[1]` Left, `[2]` Down, `[3]` Up), `reset` (inverted for active-low `.reset_rtl_0`).
- **Outputs:** `vga_red[3:0]`, `vga_green[3:0]`, `vga_blue[3:0]`, `hsync`, `vsync`.
- *[TODO: add the Nexys A7 `.xdc` pin constraints file to `/rtl` so pin assignments can be reproduced from source.]*

### Synthesis & Implementation Metrics (`rtl/tetris.xsa` → `sysdef.xml`)
Exported from **`Vivado v.2022.1` (`Build 3526262`)** targeting **`xc7a100tcsg324-1`** (`Post-Synthesis` snapshot in `sysdef.xml`):

| Resource | Used (Post-Synthesis) | Available on `7a100t` |
| :--- | :---: | :---: |
| **LUT** | `1,614` | `63,400` |
| **FF** | `1,462` | `126,800` |
| **BRAM** | `4` | `135` |
| **DSP** | `0` | `240` |

- *[TODO: verify post-implementation utilization and timing summary (`WNS`, `WHS`) in Vivado and add `.rpt` metrics here.]*

---

## Repository Layout & Build Workflow

### Directory Breakdown
- **`/rtl`**
  - `top_level.sv`: Top-level module wiring `tetris_v2_block_wrapper` and `vga_driver`.
  - `vga_driver.sv`: `640x480` VGA timing generator, `10x20` tile-to-pixel address mapper, registered control delay, and 12-bit RGB palette decoder.
  - `tetris_v2_block.bd` / `tetris_v2_block_wrapper.v`: Vivado `2022.1` IP Integrator block design and HDL wrapper.
  - `tetris.xsa`: Exported hardware platform archive containing `tetris_v2_5.bit`, `tetris_v2_5.mmi`, `tetris_v2_block.hwh`, and `sysdef.xml`.
  - *[Note: no `.xdc` constraint file is currently committed in `/rtl`.]*
- **`/sw`**
  - `main.c`: Bare-metal Tetris engine, shadow-buffer delta renderer, 16-bit LFSR RNG, and DAS/ARR GPIO button polling.
  - `lscript.ld`: MicroBlaze linker script placing code/data in `32 KB` LMB BRAM (`0x50`–`0x7FFF`) and defining `axi_bram_ctrl_0_Mem0` at `0xC0000000` (`0x2000` bytes).
- **`/assets`**
  - `tetris.gif`: Hardware gameplay demonstration GIF on Nexys A7.
  - `TetrisPixelLayout.png`: VGA horizontal/vertical sync and porch timing diagram.

### Build & Flash Workflow (Vivado `2022.1` & Vitis `2022.1`)
1. **Hardware (Vivado `2022.1`):**
   - Create/open an RTL project targeting `xc7a100tcsg324-1`, add `rtl/top_level.sv`, `rtl/vga_driver.sv`, `rtl/tetris_v2_block.bd`, `rtl/tetris_v2_block_wrapper.v`, and your Nexys A7 `.xdc` constraints `[TODO: commit .xdc]`.
   - Set `top_level` as top, run Synthesis → Implementation → Generate Bitstream, and export `.xsa` (or use the pre-exported `rtl/tetris.xsa` directly in Vitis).
2. **Firmware (Xilinx Vitis `2022.1`):**
   - Create a Vitis Platform project from `rtl/tetris.xsa` (`standalone` on `microblaze_0`).
   - Create an Application project referencing that platform, replace `src/main.c` and `src/lscript.ld` with `sw/main.c` and `sw/lscript.ld`, and build the `.elf`.
   - Connect the Digilent Nexys A7 via USB-JTAG, program the FPGA (`tetris_v2_5.bit`), and launch the MicroBlaze application on hardware.
