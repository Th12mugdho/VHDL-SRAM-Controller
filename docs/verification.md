# Verification

How the controller is verified: testbench structure, test plan, and a walkthrough of the
simulation waveforms captured in ISim (Xilinx ISE 14.7).

## Testbench structure

[`tb/tb_sram_controller.vhd`](../tb/tb_sram_controller.vhd) contains:

| Block | Role |
|---|---|
| `CLOCK_GEN` | 100 MHz clock (10 ns period), stops when `sim_done` is set |
| `DONE_MONITOR` | Generates a one-clock `done` pulse on each rising edge of `ready` |
| SRAM read model | Drives `sram_data` from `SRAM_MEMORY` only when `CE_n = 0, OE_n = 0, WE_n = 1`, else `'Z'` |
| `SRAM_WRITE_MODEL` | Writes `sram_data` into `SRAM_MEMORY` on a rising edge while `CE_n = 0, WE_n = 0` |
| `STIMULUS` | Runs the test sequence using the procedures below and prints the summary |

Procedures used by `STIMULUS`:

| Procedure | What it does |
|---|---|
| `RESET_DUT` | Holds `reset_n` low for exactly 4 clock cycles with all inputs at safe values, releases it on a falling edge, then waits one rising edge |
| `WRITE_BYTE(A, D)` | Drives address and data on a falling edge, pulses `write_req` for one clock, waits for `ready` |
| `READ_AND_CHECK(A, EXPECTED)` | Pulses `read_req`, waits for `ready`, compares `data_out` and updates the pass/fail counters |
| `SIMULTANEOUS_RW_CHECK(A, WRITE_D, EXPECTED)` | Pulses `read_req` and `write_req` together and checks that the read was serviced |

Inputs are always changed on the falling edge, half a cycle away from the rising edge where
the controller samples them, so the testbench never races the DUT.

## Test plan

| # | Stimulus | Expected | Covers |
|---|---|---|---|
| 1 | write `0xAB` → addr 0, read addr 0 | `0xAB` | lower boundary address |
| 2 | write `0x5E` → addr 1, read addr 1 | `0x5E` | |
| 3 | write `0xC3` → addr 2, read addr 2 | `0xC3` | |
| 4 | write `0x3C` → addr 3, read addr 3 | `0x3C` | |
| 5 | write `0xF0` → addr 4, read addr 4 | `0xF0` | upper nibble set |
| 6 | write `0x0F` → addr 5, read addr 5 | `0x0F` | lower nibble set |
| 7 | write `0x96` → addr 6, read addr 6 | `0x96` | |
| 8 | write `0x69` → addr 7, read addr 7 | `0x69` | upper boundary address |
| 9 | `read_req` + `write_req` on addr 3 with data `0xFF` | `0x3C` | read priority |
| 10 | read addr 3 | `0x3C` | losing write was not performed |

Data patterns alternate bits and nibbles (`0x5E`/`0xC3`, `0xF0`/`0x0F`, `0x96`/`0x69`) so a
stuck or swapped data line would show up as a mismatch.

## Result

ISim console output ([full log](reports/isim_simulation.log)):

```text
at 126 ns: Note: READ PASS: address=0 data=171
at 226 ns: Note: READ PASS: address=1 data=94
at 326 ns: Note: READ PASS: address=2 data=195
at 426 ns: Note: READ PASS: address=3 data=60
at 526 ns: Note: READ PASS: address=4 data=240
at 626 ns: Note: READ PASS: address=5 data=15
at 726 ns: Note: READ PASS: address=6 data=150
at 826 ns: Note: READ PASS: address=7 data=105
at 876 ns: Note: SIMULTANEOUS R/W PASS: READ has priority
at 926 ns: Note: READ PASS: address=3 data=60
at 955 ns: Note: ==============================================
at 955 ns: Note: SRAM CONTROLLER TESTBENCH COMPLETED
at 955 ns: Note: TOTAL TESTS = 10
at 955 ns: Note: PASSED      = 10
at 955 ns: Note: FAILED      = 0
at 955 ns: Note: ==============================================
```

> The log was recorded with an earlier revision of the reset sequence (a fixed 25 ns wait
> instead of `RESET_DUT`'s four full clock cycles), so reset was released 10 ns earlier. With the
> testbench in this repository every timestamp shifts by +10 ns (first check at 136 ns, summary
> at 965 ns); the checks and their results are unchanged. The waveform screenshots below were
> taken with the current testbench (reset released at 40 ns).

To reproduce with GHDL, run `make sim` or one of the scripts in [`scripts/`](../scripts). The
simulation runs with `--assert-level=error`, so any `READ FAIL` report stops it with a non-zero
exit code.

## Waveform walkthrough

### 1. Reset (0–40 ns)

`reset_n` is low for four clock cycles. `read_req` and `write_req` are held low, and `ready` is
high: the controller is in `IDLE`, ready for the first request.

![Reset](figures/wave_01_reset.png)

### 2. Write request (≈ 50–60 ns)

`write_req` is raised on a falling edge and sampled on the next rising edge, where the controller
latches the address (`000`) and the write data.

![Write request](figures/wave_02_write_request.png)

### 3. Write operation (≈ 55–85 ns)

`ready` falls and `busy` rises for three clock cycles (30 ns) while the controller holds
`WE_n` low and drives `10101011` (`0xAB`) onto the SRAM data bus. At 85 ns the controller
reaches `DONE_S` and `ready` returns high; the testbench's `done` pulse follows one clock later.

![Write operation](figures/wave_03_write_operation.png)

### 4. Read request (≈ 100–110 ns)

`read_req` is pulsed for one clock with the same address.

![Read request](figures/wave_04_read_request.png)

### 5. Read operation (≈ 105–155 ns)

The request is accepted at the 105 ns edge. For the next three cycles (105–135 ns) `busy` is
high, the controller releases the bus and holds `OE_n` low, and the SRAM model drives the stored
byte. At the 135 ns edge the byte is captured in `read_data_reg`, `data_out` changes to
`10101011` and `ready` returns high; `done` pulses one clock later. Reading back exactly what was written confirms the
whole data path, not just the strobe sequencing.

![Read operation](figures/wave_05_read_operation.png)
