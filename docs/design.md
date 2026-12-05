# Design notes

Design-level reference for the SRAM controller: specification, logic formulation, state
machine, datapath and register-transfer operations. Condensed from the
[project report](pdf/project_report.pdf), with notes where the implemented RTL differs.

## 1. Specification

| Parameter | Value |
|---|---|
| Memory organisation | 8 words × 8 bits (64 bits = 8 bytes) |
| Address width | 3 bits, valid addresses `000`–`111` |
| Data width | 8 bits, `0x00`–`0xFF` |
| Memory type | Asynchronous single-port SRAM |
| Request interface | Separate `req_rd` and `req_wr`, accepted only in `IDLE` |
| Simultaneous requests | Read has priority |
| Clock | 100 MHz (10 ns period) |
| Reset | Asynchronous, active-low (`rst_n`) |
| SRAM controls | `CE_n`, `OE_n`, `WE_n`, all active-low |
| SRAM address | 3-bit, registered |
| SRAM data bus | 8-bit bidirectional tri-state |
| Timing budget | T<sub>AA</sub> = 10 ns, T<sub>WC</sub> = 10 ns |
| Wait cycles | `WAIT_CYCLES = 3` (generic) |

### Functional requirements

- Accept read or write requests only in `IDLE`.
- Register the address before starting a transaction; register `host_din` before entering `WRITE_S`.
- Give read priority when both requests are asserted together.
- `READ_S`: release the data bus, `CE_n = 0`, `OE_n = 0`, `WE_n = 1`.
- `WRITE_S`: drive the registered write data, `CE_n = 0`, `OE_n = 1`, `WE_n = 0`.
- Hold the registered SRAM address stable for the whole transaction.
- Stay in `READ_S` / `WRITE_S` for `WAIT_CYCLES` clocks.
- Capture SRAM read data before completing a read.
- Release the bidirectional bus whenever the controller is not writing.

### Timing budget

With T<sub>clk</sub> = 10 ns and `WAIT_CYCLES = 3`, the SRAM control condition is held for
3 × 10 ns = **30 ns**, three times the assumed 10 ns read access (T<sub>AA</sub>) and write
cycle (T<sub>WC</sub>). These are behavioral numbers for verifying sequencing; they do not
cover every setup, hold, pulse-width or propagation requirement of a commercial SRAM.

## 2. Logic formulation

States are written as one-hot indicator variables S<sub>I</sub>, S<sub>R</sub>, S<sub>W</sub>,
S<sub>D</sub> for the equations below; the stored encoding is the 2-bit binary in §3.

```text
CE_n      = NOT (S_R + S_W)
OE_n      = NOT  S_R
WE_n      = NOT  S_W
Drive_Bus =      S_W
Done      =      S_D
Busy      = S_R + S_W + S_D
```

![Control logic truth table](figures/control_truth_table.png)

Bidirectional bus:

```text
sram_dq = write_data_reg   when state = WRITE_S
        = 'Z'              otherwise
```

**Safety.** `Drive_Bus` must never be active during a read, otherwise the controller and the SRAM
drive the bus together (contention). `CE_n`, `OE_n` and `WE_n` are held high in `IDLE` and
`DONE_S`, so no unintended access happens across state changes.

> **Implementation note.** In `sram_controller.vhd` the `ready` output is `1` in both `IDLE` and
> `DONE_S`. The testbench derives `busy = not ready` (so `busy = S_R + S_W`) and generates a
> one-clock `done` pulse on the rising edge of `ready`.

## 3. State machine

![State diagram](figures/state_diagram.png)

### Encoding

| State | Q1 Q0 |
|---|:---:|
| `IDLE` | `00` |
| `READ_S` | `01` |
| `WRITE_S` | `10` |
| `DONE_S` | `11` |

The VHDL uses an enumerated type, so the synthesis tool is free to re-encode it. XST's FSM
extraction (`FSM Encoding Algorithm: Auto`) kept exactly this 2-bit binary encoding.

### Transition table

R = `req_rd`, W = `req_wr`, C = wait counter finished.

| Current (Q1 Q0) | R | W | C | Next (D1 D0) | Transition |
|:---:|:---:|:---:|:---:|:---:|---|
| `00` | 0 | 0 | X | `00` | IDLE → IDLE |
| `00` | 1 | X | X | `01` | IDLE → READ_S (read priority) |
| `00` | 0 | 1 | X | `10` | IDLE → WRITE_S |
| `01` | X | X | 0 | `01` | READ_S → READ_S |
| `01` | X | X | 1 | `11` | READ_S → DONE_S |
| `10` | X | X | 0 | `10` | WRITE_S → WRITE_S |
| `10` | X | X | 1 | `11` | WRITE_S → DONE_S |
| `11` | X | X | X | `00` | DONE_S → IDLE |

The report's table splits `DONE_S` on C; in the RTL `DONE_S` always returns to `IDLE` after one
cycle, which is what the last row shows.

### Moore justification

Every output (`ce_n`, `oe_n`, `we_n`, `ready`, bus enable) is decoded from the current state
only. `req_rd` / `req_wr` affect only the transition out of `IDLE` and the wait counter only the
exit from `READ_S` / `WRITE_S`. Inputs never reach the SRAM strobes combinationally, which rules
out glitches, spurious write pulses and contention caused by input changes.

### State reduction

Not applicable: each of the four states drives a distinct output combination, so four states is
already minimal.

## 4. Datapath

![Datapath and signal flow](figures/datapath_signal_flow.png)

| Register | Width | Loaded | Used |
|---|:---:|---|---|
| `addr_reg` | 3 | in `IDLE` on any request | drives `sram_addr` |
| `write_data_reg` | 8 | in `IDLE` on a write request | driven onto `sram_dq` in `WRITE_S` |
| `read_data_reg` | 8 | on the last `READ_S` cycle | drives `host_dout` |
| `wait_counter` | integer 0..`WAIT_CYCLES-1` | counts in `READ_S` / `WRITE_S` | exit condition |

## 5. Register-transfer operations

**IDLE, read request**

```text
addr_reg ← host_addr
state    ← READ_S
```

**IDLE, write request** (only if `req_rd = 0`)

```text
addr_reg       ← host_addr
write_data_reg ← host_din
state          ← WRITE_S
```

**READ_S, cycles 1–3**

```text
sram_addr = addr_reg;  CE_n = 0, OE_n = 0, WE_n = 1;  sram_dq = 'Z'
on terminal count:  read_data_reg ← sram_dq,  state ← DONE_S
```

**WRITE_S, cycles 1–3**

```text
sram_addr = addr_reg;  CE_n = 0, OE_n = 1, WE_n = 0;  sram_dq = write_data_reg
on terminal count:  state ← DONE_S
```

**DONE_S**

```text
CE_n = OE_n = WE_n = 1;  ready = 1;  host_dout = read_data_reg
state ← IDLE
```

## 6. Sequence diagrams

| Read | Write |
|---|---|
| ![Read sequence](figures/read_sequence.png) | ![Write sequence](figures/write_sequence.png) |

## 7. Synthesis

Xilinx ISE 14.7, XST, Automotive Artix-7 `xa7a100t-2I-csg324`
([full report](reports/xst_synthesis_report.syr)).

| Metric | Value |
|---|---|
| Flip-flops inferred | 23 (`addr_reg` 3, `write_data_reg` 8, `read_data_reg` 8, `state` 2, `wait_counter` 2) |
| Slice registers | 15 (the other 8 packed into IOBs) |
| Slice LUTs | 14 (3 × LUT2, 1 × LUT3, 4 × LUT4, 4 × LUT5, plus 2 inverters) |
| Tri-state buffers | 8 (`IOBUF` on `sram_dq`) |
| Bonded IOBs | 38 of 210 |
| Minimum period | 1.525 ns, Fmax ≈ 655.6 MHz |
| Critical path | `wait_counter_1` → LUT3 → `read_data_reg_7` CE (0.553 ns logic, 0.972 ns route) |
| Input setup / clock-to-out | 1.260 ns / 1.343 ns |

These are post-synthesis estimates without placement, routing or I/O timing constraints; a
board design would add pad and trace delays on the SRAM interface.

![Elaborated RTL schematic](figures/rtl_schematic.png)
