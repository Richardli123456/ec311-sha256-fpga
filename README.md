# EC311 SHA-256 on the Nexys A7-100T

This Vivado project computes SHA-256 in Verilog on the Digilent Nexys A7-100T (`xc7a100tcsg324-1`, 100 MHz). The Up button hashes the three ASCII bytes `abc`. The USB-UART interface accepts arbitrary binary messages from 0 to 65,535 bytes and returns the complete digest. Both inputs use the same padding and compression hardware.

## Program the board

1. If you downloaded the ZIP, extract the entire folder. Open `vivado/sha256.xpr` in Vivado 2024.1.
2. Connect a USB data cable to the board's **PROG / USB-UART (J6)** connector, power on the board, and put **SW15** and **SW2 through SW0** down.
3. In Vivado, select **Open Hardware Manager → Open Target → Auto Connect**. Right-click the `xc7a100t` device and choose **Program Device**. Browse to **`results/sha256_top.bit`** and click **Program**. The supplied bitstream can also be loaded from Hardware Manager without opening the project.
4. Press and release **Center** to reset. Press and release **Up**. **LED1** and **LED2** should light. The eight-digit display should read **`bA7816bF`** (letter shapes follow seven-segment conventions). LED0 may flash too briefly to see.

### Read the full fixed-message digest

Each setting of **SW2 SW1 SW0** selects one 32-bit word, from left to right. The same switches display the last completed UART hash. A switch value of 1 means up.

| SW2 SW1 SW0 | Expected `abc` word | SW2 SW1 SW0 | Expected `abc` word |
|---|---|---|---|
| 000 | `ba7816bf` | 100 | `b00361a3` |
| 001 | `8f01cfea` | 101 | `96177a9c` |
| 010 | `414140de` | 110 | `b410ff61` |
| 011 | `5dae2223` | 111 | `f20015ad` |

LED0 indicates an active transaction, LED1 a completed digest, LED2 a successful full 256-bit comparison for the button demo, and LED3 the echo switch position. LED2 clears when a UART hash begins. Change SW15 between transactions. Center clears the result and cancels an incomplete request.

## Test the USB serial link

Run the following commands in PowerShell from the extracted project folder. The Python reference test runs offline with the standard library. The board commands use PySerial. Replace `COM4` with the USB serial port shown for your board and close any terminal that already has it open.

```powershell
python host/sha256_reference.py --self-test
python -m pip install -r host/requirements.txt
python -m serial.tools.list_ports
```

1. Set **SW15 up**. Run `python host/board_test.py --port COM4 echo`. The host sends every byte value from 0 to 255 and checks the echo.
2. Set **SW15 down**. Run `python host/board_test.py --port COM4 hash --text abc`. The host sends three bytes, checks the digest against Python's `hashlib`, and prints it.
3. Leave **SW15 down**. Run `python host/board_test.py --port COM4 suite`. The host checks an unknown command and 21 messages, including empty input, all 256 byte values, padding boundaries, a 65,535-byte frame, and a short message immediately afterward. Each case must print `PASS`.

To hash binary input, use `python host/board_test.py --port COM4 hash --hex "00 ff 48 0d"` or `python host/board_test.py --port COM4 hash --file input.bin`. Text is encoded as UTF-8 without adding a newline. If a request is interrupted before its payload finishes, press Center before starting a new request.

### UART wire format

Use **115200 baud, eight data bits, no parity, one stop bit, no flow control**. Send one request and wait for the complete reply before sending another. Length and digest words are big-endian. The UART transmits the bits within each byte least significant bit first.

| Field | Encoding |
|---|---|
| Command | One byte, ASCII `H` (hex `48`) |
| Length | Two binary bytes, high byte first, counting payload bytes |
| Payload | Exactly that many raw bytes, including any zeros, control bytes, or `H` bytes |
| Digest reply | 64 lowercase hexadecimal ASCII characters followed by carriage return and line feed |
| Unknown command | The board replies with `ERR` followed by carriage return and line feed |

For `abc`, the six request bytes in hex are `48 00 03 61 62 63`. The empty request is `48 00 00`. In echo mode the board returns each byte verbatim.

## How the FPGA computes a hash

| Source | Role |
|---|---|
| `rtl/sha256_top.v`, `rtl/digest_display.v` | Synchronize the board controls, debounce Up, select a digest word, and scan eight active-low digits. |
| `rtl/uart_rx.v`, `rtl/uart_tx.v` | Sample and serialize 8N1 UART frames using enables on the 100 MHz clock. |
| `rtl/sha256_controller.v` | Parse requests, select serial or fixed-message bytes, save the digest, and send its hex representation. |
| `rtl/sha256_stream.v` | Assemble 64-byte blocks, append padding and the original bit length, and start each compression operation. |
| `rtl/sha256_schedule.v` | Maintain 16 rolling words. Compute each new word from the words 2, 7, 15 and 16 positions behind it. |
| `rtl/sha256_core.v` | Select the initial or previous hash state and execute all 64 rounds with the hardcoded round constants. |
| `host/sha256_reference.py` | Independently implement padding, word expansion, and compression in Python and compare results with `hashlib`. |

For `abc`, the padder produces a block beginning with `61 62 63 80` and ending in `00 00 00 00 00 00 00 18`, the original length of 24 bits. A 55-byte input leaves room for both the marker and the length in one block. A 56-byte input needs two blocks. A 64-byte input also needs a second block, which begins with the padding marker.

The core starts each message with the eight SHA-256 initial words. Each round spans four clocks to bound the combinational path through the 32-bit additions. After round 63, the core adds the working words back into the block's starting state. Each subsequent block uses that result. The complete digest is the concatenation of the eight final words.

## Rebuild and simulate

In the **Vivado Tcl Console**, use `cd {C:/path/to/EC311_SHA256}` to select the extracted folder. Each command below can also run from a Vivado command prompt as `vivado -mode batch -source scripts/build.tcl` or `vivado -mode batch -source scripts/simulate.tcl`.

| Vivado Tcl command | Result |
|---|---|
| `source scripts/project.tcl` | Create or reopen the project and add the supplied RTL, XDC and simulation files. |
| `source scripts/simulate.tcl` | Run three self-checking XSim testbenches. Save a transcript for each in `results/`. |
| `source scripts/build.tcl` | Rerun synthesis, implementation and bitstream generation. Save post-route timing, utilization and design-rule reports. |

For interactive waveforms, open the XPR, select **Run Simulation → Run Behavioral Simulation** and use **Run All**. The default simulation top is `tb_board`. In **Simulation Sources**, right-click `tb_core` or `tb_io` and choose **Set as Top** to inspect that testbench.

| Testbench | What it checks |
|---|---|
| `sim/tb_core.sv` | All 64 schedule words for hand-padded `abc`, its digest, two reset interruptions, and 17 streamed message lengths through 65,535 bytes. |
| `sim/tb_io.sv` | UART timing at the board baud rate, bad frames, receiver recovery, digit order and all hexadecimal glyphs. |
| `sim/tb_board.sv` | Drives top-level serial pins and reads transmitted bits, LEDs, anodes and segments. Checks echo, padding boundaries, multi-block requests, recovery, and all eight pages of the fixed demo. UART timing, switch scan and debounce counters are shortened for this bench. |

## Verification results

Vivado 2024.1 generated `results/sha256_top.bit` for the Nexys A7-100T. After routing, the 100 MHz design had **+3.227 ns** worst setup slack and **+0.020 ns** worst hold slack, with zero failing endpoints. It used **1,880 LUTs** and **2,948 registers**, with zero block RAMs or DSPs. The final design-rule check reported **zero violations**. See `results/timing.rpt`, `results/utilization.rpt`, and `results/drc.rpt`.

All three XSim testbenches passed. Their transcripts are in `results/tb_core.log`, `results/tb_io.log` and `results/tb_board.log`. The independent Python reference matched `hashlib` on all 21 suite inputs. On November 27, 2026, Hardware Manager found zero JTAG targets and Windows found no board serial port. The physical echo test, button demo and host hash suite still require a connected board.

The algorithm follows sections 4–6 of the [NIST Secure Hash Standard](https://nvlpubs.nist.gov/nistpubs/fips/nist.fips.180-4.pdf). Pin assignments and the USB programming connector are documented in the [Digilent master constraints](https://github.com/Digilent/digilent-xdc/blob/master/Nexys-A7-100T-Master.xdc) and [Nexys A7 reference manual](https://digilent.com/reference/_media/reference/programmable-logic/nexys-a7/nexys-a7_rm.pdf).
