# Gweike 3 kW Screw Compressor — 1-Phase 230 V to 3-Phase 400 V VFD Mod (`EV510E-0037G-T4`)

Full parameter dumps, RS485 Modbus tools, photos, and wiring notes for converting a 1-phase 230 V **Gweike / Huitong Xinda 3.7 kW PM screw compressor** (OEM drive **`EV510E-0037G-S2/T4`**) to a true 3-phase 400 V **Nanjing Oulu `EV510E-0037G-T4`** VFD.

- **Wiki guide:** [gweike-m-series.theyieldpoint.com/faq/compressor-3phase-mod](https://gweike-m-series.theyieldpoint.com/faq/compressor-3phase-mod)
- **Site:** [theyieldpoint.com](https://theyieldpoint.com)
- **Running videos:**
  - [Side-by-side comparison while running at 200.00 Hz (MP4)](media/compressor-running-side-by-side.mp4)
  - [Full cabinet tour while running at 200.00 Hz (MP4)](media/compressor-running-cabinet-tour.mp4)

![Old 1-phase EV510E-0037G-S2/T4 held next to the smaller 3-phase EV510E-0037G-T4 mounted in the compressor cabinet](images/old-vfd-vs-new-vfd-installed.jpg)

---

## Why This Works (and Why the Old Drive Failed)

The factory 1-phase 230 V OEM drive (**`EV510E-0037G-S2/T4`**, `AC. 1PH 220V` → `3.7kW 9A 0V-400V`) uses an internal voltage-doubler / boost front end to drive an 8-pole 200 Hz permanent magnet synchronous motor (PMSM).

On the bench, the old drive's DC bus idled at **`640.0 V`** (`d0-02 = 6391..6400`), but its fault log (`P9-14`–`P9-45`) recorded three **`Err09` (DC Bus Undervoltage)** trips where the bus collapsed under ~5 A load:

| Fault Slot | Frequency | Current | DC Bus Collapsed To |
| :--- | :--- | :--- | :--- |
| Latest (`P9-14`) | `136.18 Hz` | `5.58 A` | **`266.8 V`** |
| Previous (`P9-15`) | `138.69 Hz` | `5.43 A` | **`272.2 V`** |
| Oldest (`P9-16`) | `157.81 Hz` | `4.81 A` | **`265.8 V`** |

Dumping all **951 registers** from both drives over RS485 showed:
- Both drives run the **exact same `61.157` firmware** (`P7-10 = 61`, `P7-11 = 157`) and identical register map (`0` missing registers).
- The compressor cabinet **already had the mounting holes for the smaller 3-phase `EV510E-0037G-T4` punched from the factory** — zero drilling required.
- On 3-phase 400 V, the `EV510E-0037G-T4` holds a steady **`566.9 V`** DC bus.

| Old 1-Phase Drive (`EV510E-0037G-S2/T4`) | New 3-Phase Drive (`EV510E-0037G-T4`) |
| :---: | :---: |
| ![Old 1-phase EV510E-0037G-S2/T4 nameplate](images/old-vfd-nameplate-s2-t4.jpg) | ![New 3-phase EV510E-0037G-T4 nameplate](images/new-vfd-nameplate-t4.jpg) |

---

## Critical Wiring Notes

### 1. Do NOT Put 400 V on the 230 V Auxiliaries
Inside the cabinet, the two `RT18-32X` fuse holders feed:
- The **control transformer** (confirmed **`0–220V` primary on terminals `1–4`**, outputting `220V/43VA` for coils/valves + `20V/20VA` for the MAM controller)
- The **`TENGEN TGC1-1201`** contactor feeding the **230 V single-phase cooling fan** (with its separate CT ring below it)

Wire it cleanly:
- **VFD `R / S / T` + `PE`:** 3-phase 400 V (`L1 / L2 / L3`) + Protective Earth.
- **`RT18-32X` auxiliary fuses:** Keep on **one phase + Neutral (`L + N` = 230 V)** — never across two phases (`400 V`).

![Cabinet TENGEN TGC1-1201 contactor, RT18-32X fuses, fan CT, and 0-220V control transformer](images/cabinet-contactor-ct-transformer.jpg)

### 2. Control & RS485 Terminals (1-to-1 Match)

| Wire Label | VFD Terminal | Function |
| :--- | :--- | :--- |
| `A2` (red) | `485+` | Modbus RTU RS485+ to MAM controller |
| `B2` (blue) | `485-` | Modbus RTU RS485- to MAM controller |
| `PE` | `GND` | Cable shield / ground (plus chassis lug on right screw) |
| `1` | `+24V` | 24 V DC supply out to controller I/O loop |
| `2` | `COM` | 24 V common |
| `4` | `TA` | Relay 1 Common |
| `6` | `TB` | Relay 1 NC — fail-safe VFD fault interlock (`P5-02 = 2`) |

| Original VFD Power & Control Wiring | New 3-Phase VFD Installed & Powered |
| :---: | :---: |
| ![Original VFD control and power terminal wiring](images/old-vfd-wiring-terminals.jpg) | ![New EV510E-0037G-T4 mounted and powered in cabinet](images/new-vfd-installed-powered.jpg) |

---

## Three Gotchas That Catch People Out

1. **Stock `EV510E` Modbus uses an 8-byte reply frame (`Pd-05 = 30`) and `8N2` (`Pd-01 = 0`)**:
   Out of the box, reading a register returns an 8-byte frame (`01 03 00 02 <hi> <lo> <crc>`), which the MAM controller ignores. You must set **`Pd-05 = 31`** (standard 7-byte Modbus RTU) and **`Pd-01 = 3`** (`9600 8N1`).
2. **Modbus current scaling (`Pd-06 = 1`)**:
   Factory default `Pd-06 = 0` reports current in `0.01 A` units instead of `0.1 A`, causing the MAM controller to read `10x` too high (e.g., `8.5 A` shows as `85 A`).
3. **Motor rotation (`P0-09 = 1` or swap two output leads)**:
   With `U1 / V1 / W1` wired identically to the old drive, the 3-phase `-T4` board spun the motor backwards on first start. Set **`P0-09 = 1`** on the keypad (or swap any two of `U1 / V1 / W1` with power off and DC bus discharged). **Always bump-check screw airend rotation immediately on first start.**

---

## Parameters Changed (23 RS485 Writes + `P0-09`)

Core motor ratings (`P1-00 = 2`, `P1-01 = 37`, `P1-02 = 380`, `P1-03 = 900`) and fault relay (`P5-02 = 2`) already matched out of the box.

Write these in order (so `P0-10` unlocks `200.00 Hz`, `P1-04`/`P1-05` are set before `P1-16..20` and `P2-13..16`, and `Pd-01` is written last):

| Order | Param | Hex Addr | Default | New Value | Meaning |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `P0-10` | `0xF00A` | `5000` | **`20000`** | Max frequency `200.00 Hz` |
| 2 | `P0-12` | `0xF00C` | `5000` | **`20000`** | Upper frequency limit `200.00 Hz` |
| 3 | `P0-14` | `0xF00E` | `0` | **`10000`** | Lower frequency limit `100.00 Hz` |
| 4 | `P0-02` | `0xF002` | `0` | **`2`** | Command source = RS485 |
| 5 | `P0-03` | `0xF003` | `0` | **`9`** | Frequency source = RS485 |
| 6 | `P1-04` | `0xF104` | `5000` | **`20000`** | Rated motor frequency `200.00 Hz` (8-pole PMSM) |
| 7 | `P1-05` | `0xF105` | `1500` | **`3000`** | Rated motor speed `3000 RPM` |
| 8 | `P1-16` | `0xF110` | `1024` | **`2272`** | Stator resistance `2.272 Ω` |
| 9 | `P1-17` | `0xF111` | `586` | **`1223`** | $L_d$ inductance `12.23 mH` |
| 10 | `P1-18` | `0xF112` | `586` | **`2605`** | $L_q$ inductance `26.05 mH` |
| 11 | `P1-20` | `0xF114` | `3000` | **`3650`** | Back-EMF `365.0 V` |
| 12 | `P2-13` | `0xF20D` | `3000` | **`6862`** | Vector loop tuning |
| 13 | `P2-14` | `0xF20E` | `500` | **`2035`** | Vector loop tuning |
| 14 | `P2-15` | `0xF20F` | `3000` | **`6862`** | Vector loop tuning |
| 15 | `P2-16` | `0xF210` | `500` | **`2035`** | Vector loop tuning |
| 16 | `P2-25` | `0xF219` | `0` | **`1`** | Flux-weakening / vector parameter |
| 17 | `P2-33` | `0xF221` | `100` | **`150`** | Current loop / SVC filter |
| 18 | `P5-03` | `0xF503` | `0` | **`1`** | Output terminal setting |
| 19 | `P5-04` | `0xF504` | `1` | **`0`** | Output terminal setting |
| 20 | `P9-75` | `0xF94B` | `11` | **`0`** | Disable initial-position fault on restart |
| 21 | `Pd-06` | `0xFD06` | `0` | **`1`** | Modbus current resolution = `0.1 A` |
| 22 | `Pd-05` | `0xFD05` | `30` | **`31`** | Standard 7-byte Modbus RTU frame |
| 23 | `Pd-01` | `0xFD01` | `0` | **`3`** | Serial framing = `8N1` |
| — | `P0-09` | `0xF009` | `0` | **`1`** | Reverse running direction *(set on keypad after test bump, or use `-ReverseRotation`, or swap two of `U1/V1/W1`)* |

### Parameters Intentionally Kept at `-T4` Defaults (Do NOT Copy)
- **`P9-12` (`11` vs old `10`):** Keeps 3-phase input phase-loss protection **ON**.
- **`A5-06` (`3500` vs old `3200`):** Keeps the 3-phase `350.0 V` DC bus undervoltage trip.
- **`PE-37` (`0` vs old `1`):** Internal factory board flag above `PE-31`.
- **`A2-05`, `P7-09/13/14`, `P9-14..45`:** Unused Motor 2 speed, usage counters, and old fault history.

---

## Repository Contents

### `backups/`
- [`vfd_old_1ph_full.csv`](backups/vfd_old_1ph_full.csv) — Complete 951-register dump of the original 1-phase 230 V `EV510E-0037G-S2/T4`
- [`vfd_new_t4_defaults.csv`](backups/vfd_new_t4_defaults.csv) — Complete 951-register factory-default dump of the new `EV510E-0037G-T4`
- [`vfd_new_t4_configured.csv`](backups/vfd_new_t4_configured.csv) — Full 951-register readback verification over `9600 8N1` standard Modbus RTU after writing all 23 parameters *(captured right before setting `P0-09 = 1` on the keypad during the motor bump test)*

### `scripts/` (Zero-Dependency Windows PowerShell)

Disconnect `A2` (`485+`) and `B2` (`485-`) from the MAM controller before connecting a USB-to-RS485 adapter (`A/+` → `485+`, `B/-` → `485-`).

```powershell
# 1. Dump any EV510 / EV510E drive (auto-detects baud, 8N2/8N1, and 8-byte/7-byte framing)
powershell -ExecutionPolicy Bypass -File .\scripts\dump_ev510.ps1 -ComPort COM8 -OutFile my_vfd.csv

# 2. Diff two dumps
powershell -ExecutionPolicy Bypass -File .\scripts\diff_ev510.ps1 -OldCsv .\backups\vfd_old_1ph_full.csv -NewCsv .\backups\vfd_new_t4_defaults.csv

# 3. Preview writes (safe dry-run by default)
powershell -ExecutionPolicy Bypass -File .\scripts\write_ev510_t4.ps1 -ComPort COM8

# 4. Write all 23 parameters (plus P0-09=1 if -ReverseRotation is passed) and verify over 9600 8N1
powershell -ExecutionPolicy Bypass -File .\scripts\write_ev510_t4.ps1 -ComPort COM8 -Apply -ReverseRotation
```

---

## Disclaimer

Working inside a 400 V / 640 V DC VFD cabinet can kill you. Isolate mains power and wait for the DC bus capacitors to bleed down before touching power terminals, and **never** run a rotary screw airend backwards. Use at your own risk.
