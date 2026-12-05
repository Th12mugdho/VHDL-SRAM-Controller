<p align="center">
  <img src="docs/figures/banner.svg" alt="VHDL SRAM Controller" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Th12mugdho/VHDL-SRAM-Controller/actions/workflows/simulate.yml"><img src="https://github.com/Th12mugdho/VHDL-SRAM-Controller/actions/workflows/simulate.yml/badge.svg" alt="Simulation"></a>
  <img src="https://img.shields.io/badge/HDL-VHDL--93%20%7C%202008-1f6feb" alt="VHDL">
  <img src="https://img.shields.io/badge/tools-Xilinx%20ISE%2014.7%20%7C%20GHDL-6e40c9" alt="Tools">
  <img src="https://img.shields.io/badge/target-Artix--7-e36209" alt="Target">
  <img src="https://img.shields.io/badge/license-MIT-2ea043" alt="License">
</p>

A synthesizable, FSM-based **VHDL controller for an 8-word × 8-bit asynchronous single-port SRAM**.
It turns synchronous read/write requests from a host into correctly sequenced active-low
`CE_n` / `OE_n` / `WE_n` strobes, holds the address and write data stable for the whole
transaction, and manages the bidirectional tri-state data bus so the controller and the SRAM
never drive it at the same time.

Built as the course project for **EEE413 Digital System Design** at BRAC University (Summer 2026).

---

## Contents

- [Highlights](#highlights)
- [Repository layout](#repository-layout)
- [Architecture](#architecture)
- [Finite state machine](#finite-state-machine)
- [Datapath](#datapath)
- [Read and write transactions](#read-and-write-transactions)
- [Synthesis results](#synthesis-results)
- [Verification](#verification)
- [Getting started](#getting-started)
- [Limitations and future work](#limitations-and-future-work)
- [Documentation](#documentation)
- [Team](#team)
- [License](#license)

## Highlights

| | |
|---|---|
| **Memory** | 8 words × 8 bits (64 bits), 3-bit address `000`–`111` |
| **Control** | 4-state Moore FSM: `IDLE`, `READ_S`, `WRITE_S`, `DONE_S` |
| **Timing** | `WAIT_CYCLES` generic (default 3 → 30 ns access window at 100 MHz) |
| **Bus safety** | Controller drives `sram_dq` only in `WRITE_S`; high-Z everywhere else |
| **Arbitration** | Read wins when `req_rd` and `req_wr` arrive in the same cycle |
| **Reset** | Asynchronous, active-low `rst_n` |
| **Footprint** | 15 slice registers + 8 IOB flip-flops, 14 LUTs on Artix-7 (< 1 % of the device) |
| **Fmax** | ≈ 655.6 MHz post-synthesis (1.525 ns minimum period, XST) |
| **Verification** | Self-checking testbench: 10 checks, 10 passed, 0 failed (ISim) |

## Repository layout

```text
VHDL-SRAM-Controller/
├── rtl/
│   └── sram_controller.vhd        # synthesizable controller (the design)
├── tb/
│   └── tb_sram_controller.vhd     # self-checking testbench + behavioral SRAM model
├── scripts/
│   ├── run_sim.sh                 # GHDL compile + run (Linux / macOS / Git Bash)
│   └── run_sim.ps1                # GHDL compile + run (Windows PowerShell)
├── docs/
│   ├── design.md                  # full design notes: equations, tables, RTL transfers
│   ├── verification.md            # test plan and waveform walkthrough
│   ├── figures/                   # diagrams, schematics and waveforms
│   ├── reports/                   # original XST synthesis report and ISim log
│   └── pdf/                       # original project report and presentation slides
├── .github/workflows/simulate.yml # CI: runs the testbench with GHDL on every push
├── Makefile
└── LICENSE
```

## Architecture

<p align="center">
  <img src="docs/figures/system_block_diagram.svg" alt="System block diagram" width="90%">
</p>

The controller sits between a synchronous host (a CPU, or the testbench) and the asynchronous
SRAM. Only `rtl/sram_controller.vhd` is synthesizable; the SRAM model and the stimulus live in
the testbench and form a repeatable verification environment.

### Entity ports

| Port | Dir | Width | Description |
|---|:---:|:---:|---|
| `clk` | in | 1 | System clock (100 MHz in simulation) |
| `rst_n` | in | 1 | Asynchronous, active-low reset |
| `req_rd` | in | 1 | Read request, sampled in `IDLE` |
| `req_wr` | in | 1 | Write request, sampled in `IDLE` |
| `host_addr` | in | 3 | Word address `000`–`111` |
| `host_din` | in | 8 | Data to write |
| `ready` | out | 1 | `1` in `IDLE` and `DONE_S` (controller can accept or has just finished) |
| `host_dout` | out | 8 | Registered read data |
| `sram_addr` | out | 3 | Registered address to the SRAM |
| `ce_n` | out | 1 | SRAM chip enable, active-low |
| `oe_n` | out | 1 | SRAM output enable, active-low |
| `we_n` | out | 1 | SRAM write enable, active-low |
| `sram_dq` | inout | 8 | Bidirectional tri-state SRAM data bus |

`busy` and the one-clock `done` pulse described in the report are derived from `ready` in the
testbench (`busy = not ready`, `done` = rising edge of `ready`).

<p align="center">
  <img src="docs/figures/rtl_top_level.png" alt="RTL top-level symbol" width="38%">
</p>

## Finite state machine

<table>
<tr>
<td width="45%"><img src="docs/figures/state_diagram.png" alt="State diagram"></td>
<td width="55%"><img src="docs/figures/state_transition_table.png" alt="State transition table"></td>
</tr>
</table>

| State | Encoding | Purpose | Leaves when |
|---|:---:|---|---|
| `IDLE` | `00` | Wait for a request; latch `host_addr` (and `host_din` for writes) | `req_rd = 1` → `READ_S`, else `req_wr = 1` → `WRITE_S` |
| `READ_S` | `01` | Assert `CE_n = 0`, `OE_n = 0`; bus released; capture `sram_dq` on the last cycle | after `WAIT_CYCLES` cycles → `DONE_S` |
| `WRITE_S` | `10` | Assert `CE_n = 0`, `WE_n = 0`; drive `write_data_reg` onto `sram_dq` | after `WAIT_CYCLES` cycles → `DONE_S` |
| `DONE_S` | `11` | All strobes high; signal completion | always, after one cycle → `IDLE` |

The machine is **Moore**: every output is decoded from the current state alone, so request
inputs can never glitch the SRAM strobes. The diagram draws a counter on `DONE_S` for
generality; in the RTL `DONE_S` always lasts exactly one clock.

### Output logic

<p align="center">
  <img src="docs/figures/control_truth_table.png" alt="Control logic truth table" width="80%">
</p>

```text
CE_n      = NOT (S_R + S_W)      -- chip enabled while reading or writing
OE_n      = NOT  S_R             -- SRAM may drive the bus only while reading
WE_n      = NOT  S_W             -- write strobe only while writing
Drive_Bus =      S_W             -- controller owns sram_dq only while writing
Done      =      S_D
Busy      = S_R + S_W + S_D
```

> **Note.** The table and the `Busy` equation are the design-level intent from the report. In the
> implemented RTL, `ready` is high in `DONE_S` (so the host sees completion immediately), which
> makes the testbench's `busy = not ready` equal to `S_R + S_W`.

More detail (register transfers, timing budget, design constraints) is in
[docs/design.md](docs/design.md).

## Datapath

<p align="center">
  <img src="docs/figures/datapath_signal_flow.png" alt="Datapath and signal flow" width="60%">
</p>

- **Address register** latches `host_addr` in `IDLE` and drives `sram_addr` for the whole transaction.
- **Write-data register** latches `host_din` in `IDLE`, so the host may change its inputs mid-write.
- **Tri-state driver** puts `write_data_reg` on `sram_dq` only in `WRITE_S`; otherwise the bus is `'Z'`.
- **Read-data register** captures `sram_dq` on the final `READ_S` cycle and holds it on `host_dout`.

## Read and write transactions

<table>
<tr>
<th>Read</th>
<th>Write</th>
</tr>
<tr>
<td><img src="docs/figures/read_sequence.png" alt="Read sequence diagram"></td>
<td><img src="docs/figures/write_sequence.png" alt="Write sequence diagram"></td>
</tr>
</table>

Cycle by cycle at 100 MHz with `WAIT_CYCLES = 3`:

| Cycle | 0 | 1 | 2 | 3 | 4 |
|---|---|---|---|---|---|
| State | `IDLE` (request latched) | `READ_S` / `WRITE_S` | `READ_S` / `WRITE_S` | `READ_S` / `WRITE_S` (read data captured) | `DONE_S` |
| `ready` | 1 | 0 | 0 | 0 | 1 |

A transaction occupies **5 clock cycles (50 ns)** from request to return to `IDLE`, with the
SRAM strobes active for 30 ns.

## Synthesis results

Synthesized with **Xilinx ISE 14.7 (XST)** for the Automotive Artix-7 `xa7a100t-2I-csg324`
([full report](docs/reports/xst_synthesis_report.syr)):

| Resource | Used | Available | Utilisation |
|---|---:|---:|---:|
| Slice registers | 15 | 126 800 | < 1 % |
| Slice LUTs | 14 | 63 400 | < 1 % |
| IOB flip-flops | 8 | n/a | n/a |
| Bonded IOBs | 38 | 210 | 18 % |
| BUFG | 1 | 32 | 3 % |

| Timing (speed grade -2) | Value |
|---|---|
| Minimum period | **1.525 ns** (Fmax ≈ **655.6 MHz**) |
| Critical path | `wait_counter` → `read_data_reg` clock enable (1 LUT level) |
| Input setup before clock | 1.260 ns |
| Clock to output | 1.343 ns |

XST inferred 23 flip-flops in total (3-bit address, two 8-bit data registers, 2-bit state,
2-bit counter); 8 of them were packed into IOBs, leaving the 15 slice registers above. The FSM
was extracted with the encoding `IDLE = 00`, `READ_S = 01`, `WRITE_S = 10`, `DONE_S = 11`,
the same as the hand-derived state table. The 655.6 MHz figure is a post-synthesis estimate
without placement, routing or I/O constraints.

<p align="center">
  <img src="docs/figures/rtl_schematic.png" alt="Elaborated RTL schematic" width="95%">
</p>

## Verification

The testbench in [`tb/tb_sram_controller.vhd`](tb/tb_sram_controller.vhd) is **self-checking**:
it compares every read against the expected value and prints a pass/fail summary.

| # | Test | Expectation |
|---|---|---|
| 1–8 | Write a distinct byte to each address `0`–`7`, then read it back | Read data equals the written byte |
| 9 | Assert `req_rd` and `req_wr` together on address 3 with write data `0xFF` | Read wins: returns `0x3C` |
| 10 | Read address 3 again | Still `0x3C`: the losing write never happened |

Result from ISim (ISE 14.7), see the [simulation log](docs/reports/isim_simulation.log):

```text
Note: READ PASS: address=0 data=171
Note: READ PASS: address=1 data=94
...
Note: READ PASS: address=7 data=105
Note: SIMULTANEOUS R/W PASS: READ has priority
Note: READ PASS: address=3 data=60
Note: SRAM CONTROLLER TESTBENCH COMPLETED
Note: TOTAL TESTS = 10
Note: PASSED      = 10
Note: FAILED      = 0
```

### Waveforms

**Reset (0–40 ns).** `reset_n` is held low for four clock cycles; requests are forced low and
`ready` is high, so the controller sits in `IDLE`.

![Reset waveform](docs/figures/wave_01_reset.png)

**Write (≈ 50–85 ns).** `write_req` is accepted at the next rising edge, `busy` goes high for
three cycles while `0b10101011` (`0xAB`) is driven onto the SRAM bus, then `done` pulses.

![Write request](docs/figures/wave_02_write_request.png)
![Write operation](docs/figures/wave_03_write_operation.png)

**Read (≈ 100–155 ns).** `read_req` starts a read of the same address at 105 ns; after the
three-cycle access window `data_out` shows `10101011` at 135 ns, confirming the written value
was stored and returned.

![Read request](docs/figures/wave_04_read_request.png)
![Read operation](docs/figures/wave_05_read_operation.png)

A fuller walkthrough is in [docs/verification.md](docs/verification.md).

## Getting started

### GHDL (open source)

Requires [GHDL](https://github.com/ghdl/ghdl) on your `PATH`.

```bash
make sim            # analyse, elaborate and run the testbench
make wave           # also dump build/tb_sram_controller.ghw for GTKWave
make clean
```

Without `make`:

```bash
./scripts/run_sim.sh              # Linux, macOS, Git Bash
```

```powershell
.\scripts\run_sim.ps1             # Windows PowerShell
```

The scripts exit with a non-zero status if any check fails, which is what the
[CI workflow](.github/workflows/simulate.yml) relies on.

### Xilinx ISE 14.7 (original flow)

1. **New Project** → family *Automotive Artix7*, device `xa7a100t`, package `csg324`, speed `-2I`,
   preferred language VHDL.
2. **Add Source**: `rtl/sram_controller.vhd` (Implementation) and `tb/tb_sram_controller.vhd`
   (Simulation).
3. In the **Simulation** view select `tb_sram_controller` → *Simulate Behavioral Model*. Run for
   1000 ns; the pass/fail summary appears in the ISim console.
4. In the **Implementation** view select `sram_controller` → *Synthesize - XST* to reproduce the
   utilisation and timing figures.

### AMD Vivado

The sources are plain VHDL and also work in Vivado: add the RTL as a design source, the
testbench as a simulation source, run *Behavioral Simulation* for 1 µs, then *Synthesis*.
Utilisation and timing will differ slightly from the XST numbers above.

## Limitations and future work

- **Fixed access time.** `WAIT_CYCLES` is set at elaboration; a run-time programmable wait
  register would suit SRAMs of different speeds.
- **Fixed widths.** Address and data widths are 3 and 8 bits; promoting them to generics would
  make the block reusable for larger memories.
- **Single outstanding transaction.** No burst, pipelining, queuing or multi-port arbitration.
- **Simplified memory model.** The design budget assumes T<sub>AA</sub> = T<sub>WC</sub> = 10 ns;
  the testbench model answers reads combinationally and samples writes on the clock edge. Real
  deployment needs `WAIT_CYCLES` derived from a datasheet, with setup/hold margin.
- **No error protection.** ECC, parity or scrubbing would be needed for reliability-sensitive use.
- **Hardware bring-up.** Next step is running the design on an FPGA board with a physical
  asynchronous SRAM.

## Documentation

| Document | Description |
|---|---|
| [docs/design.md](docs/design.md) | Specification, Boolean equations, truth/transition tables, register-transfer operations |
| [docs/verification.md](docs/verification.md) | Test plan, testbench structure, waveform walkthrough |
| [docs/reports/xst_synthesis_report.syr](docs/reports/xst_synthesis_report.syr) | XST synthesis report (utilisation, timing, FSM extraction) |
| [docs/reports/isim_simulation.log](docs/reports/isim_simulation.log) | ISim console log of the testbench run |
| [docs/pdf/project_report.pdf](docs/pdf/project_report.pdf) | Full project report (37 pages) |
| [docs/pdf/presentation_slides.pdf](docs/pdf/presentation_slides.pdf) | Presentation slides |

## Team

**EEE413 · Section 01 · Group 15**, BRAC University, Department of Electrical and Electronic Engineering

- Fairooz Aniqa Protiva
- Mahadi Hasan Tamim
- Md. Tasneemul Hassan
- Mashfiqur Rahman
- T M Yasir Arafat

Supervised by **Dr. Abu S.M. Mohsin**, Associate Professor, Department of EEE, BRAC University.

## License

Released under the [MIT License](LICENSE).
