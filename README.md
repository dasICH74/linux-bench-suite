# Linux Benchmark Suite (fish)

Portable helper functions for short, repeatable desktop benchmark runs on Linux.
One command measures CPU, memory, compression, thermals under load, NVMe, GPU,
scheduling latency and boot time. Each run lands in its own timestamped
directory with `results.csv` plus the system context, and runs can be compared
side by side or aggregated over several repetitions.

## Features

- Single-file fish script; no daemon, no configuration required
- Missing tools are recorded as `nan` instead of aborting the run
- Captures system context next to the numbers (kernel cmdline, memory speed,
  CPU frequency driver, scheduler, power profile, mount options)
- Stable, machine-readable CSV (`metric,value,unit,dir`) for spreadsheet or
  CI consumption
- `bench-compare`: delta table with a better/worse verdict per metric
- `bench-spread`: median / min / max / spread across N runs
- `bench-mangohud`: avg FPS, 1% Low, p99 and median frame time from MangoHud CSV
- Root only for `dmidecode` and `cyclictest`; an interactive `bench-run`
  renews the sudo timestamp itself, a non-interactive one only warns

## Requirements

- Linux, fish shell — tested with fish 4.9.3 / 4.10.0 (`string`, `math`,
  `argparse`, `status` are used; older versions are untested)
- Optional measurement tools: `inxi`, `lm_sensors` (`sensors`), `sysbench`,
  `p7zip` (`7z`), `stress-ng`, `fio`, `vulkan-tools`, `vkmark`, `glmark2`,
  `rt-tests` (`cyclictest`), `systemd-analyze`, `btrfs-progs`, `dmidecode`,
  `util-linux` (`column`)
- A running Wayland or X11 session for `vkmark` / `glmark2`
- Root (via `sudo -v`) only for `dmidecode` and `cyclictest`

Example install commands (package names differ between distributions):

```sh
# Arch / CachyOS
sudo pacman -S --needed fish inxi lm_sensors sysbench p7zip stress-ng fio \
     vulkan-tools vkmark glmark2 rt-tests util-linux dmidecode btrfs-progs

# Debian / Ubuntu
sudo apt install fish inxi lm-sensors sysbench p7zip-full stress-ng fio \
     vulkan-tools vkmark glmark2-wayland rt-tests util-linux dmidecode btrfs-progs
# on an X11 session use glmark2 (or glmark2-x11) instead of glmark2-wayland
```

## Install

```sh
git clone https://github.com/<your-user>/linux-bench-suite.git
cd linux-bench-suite
./install.sh
```

`install.sh` syntax-checks the script, copies it to
`~/.config/fish/conf.d/bench.fish` and lists any missing optional tools.
Open a new fish shell, or `source ~/.config/fish/conf.d/bench.fish`.

Without installing, the script can be sourced directly (`source ./bench.fish`).

## Usage

```fish
sudo -v                        # cache credentials once; bench-run also renews them interactively
bench-baseline 01-baseline     # short system snapshot
bench-run -t 01-baseline-a     # full run: ~/bench/<timestamp>-01-baseline-a/
bench-run -q -t smoke          # quick run: 30 s stress-ng, no fio, no cyclictest
bench-run -D 60 -t lat-60      # cyclictest for 60 s instead of the default 15 s
bench-compare ~/bench/<run-a> ~/bench/<run-b>
bench-spread ~/bench/<a> ~/bench/<b> ~/bench/<c>
bench-mangohud ~/bench/<run>/MangoHud.csv
bench-context                  # context files only (no measurements)
```

Typical 3-run reference series:

```fish
bench-run -t 01-baseline-a
sleep 60
bench-run -t 01-baseline-b
sleep 60
bench-run -t 01-baseline-c
bench-spread (command ls -d ~/bench/*-01-baseline-*)
bench-compare ~/bench/<A-run> ~/bench/<B-run>
```

### `bench-run` options

| Option | Meaning |
|---|---|
| `-t TAG` | suffix of the output directory: `$BENCH_DIR/<timestamp>-<TAG>` |
| `-q` | quick: 30 s stress-ng, no fio, no cyclictest |
| `-D N` | cyclictest duration in seconds (default 15, allowed 5-300); the timeout scales with it |

### Metrics

| Metric | Unit | Better | Tool |
|---|---|---|---|
| `latency_max` | µs | lower | `cyclictest -m -Sp80 -i1000 -t -h400 -D <N> -q`, max across all threads |
| `cpu_single_events` | events/s | higher | `sysbench cpu`, 1 thread, prime 20000, 30 s |
| `cpu_multi_events` | events/s | higher | `sysbench cpu`, all threads, 30 s |
| `mem_bandwidth` | MiB/s | higher | `sysbench memory`, all threads, 30 s |
| `cpu_7zip_mips` | MIPS | higher | `7z b`, total of all threads |
| `stress_bogo_ops` | ops/s | higher | `stress-ng --cpu`, `matrixprod`, 60 s (30 s with `-q`) |
| `temp_max_stress` | °C | lower | peak sensor temperature during the stress-ng phase (`temps.log`) |
| `nvme_seqread` | MiB/s | higher | `fio`, 2 GiB sequential read, `bs=1M`, `iodepth=32` (full run only) |
| `nvme_randread` | MiB/s | higher | `fio`, 2 GiB random read, `bs=4k`, `iodepth=32` (full run only) |
| `gpu_vkmark` | score | higher | `vkmark` (Vulkan) |
| `gpu_glmark2` | score | higher | `glmark2` (OpenGL) |
| `boot_seconds` | s | lower | `systemd-analyze` total |
| `boot_firmware` | s | lower | `systemd-analyze`: firmware (UEFI) time |
| `boot_loader` | s | lower | `systemd-analyze`: boot loader time |
| `boot_kernel` | s | lower | `systemd-analyze`: kernel time |
| `boot_initrd` | s | lower | `systemd-analyze`: initrd time |
| `boot_userspace` | s | lower | `systemd-analyze`: userspace time |

fio bandwidth is normalized to MiB/s; KiB/KB, GiB/GB, TiB/TB, PiB/PB and B/s
are accepted.

### Output layout

```
~/bench/20261225-090355-01-baseline-a/
├── results.csv            metric,value,unit,dir
├── temps.log              epoch + temperature, one line per second
├── cyclictest.log         raw cyclictest output (full run only)
├── 7z.log                 raw 7zip output
├── stress.log             raw stress-ng output
├── vkmark.log             raw vkmark output
├── glmark2.log            raw glmark2 output
├── systemd-analyze.log    raw systemd-analyze output (first two lines)
├── fio_seqwrite.log       raw fio output (full run only)
├── fio_seqread.log
├── fio_randread.log
├── sampler.pid            PID file of the temperature sampler
├── inxi.txt               inxi -Fxxxz
├── cmdline.txt            /proc/cmdline
├── scx.txt                scxctl get (if available)
├── powerprofile.txt       powerprofilesctl get (if available)
├── cpupower.txt           cpupower frequency-info (if available)
├── amd_pstate.txt         /sys/devices/system/cpu/amd_pstate/status (if present)
├── dmidecode-memory.txt   memory size, speed, part numbers (root)
├── sensors-idle.txt       sensors before the run
├── mount.txt              root mount options
├── boot.txt               systemd-analyze (bench-baseline only)
└── btrfs.txt              btrfs filesystem usage (bench-baseline only)
```

### Rules for a valid comparison

1. Change exactly one parameter between two measurement series.
2. Take 3 runs per state and compare medians, not the best single run.
3. Keep the frame constant: power profile, CPU governor/EPP, scheduler,
   background load, display state.
4. Respect the run-to-run spread you measured: only treat differences larger
   than that spread as signal.
5. Let the machine cool down between runs (fixed 60 s is a minimum; more is
   better on small coolers) and log the temperatures from `temps.log`.
6. Record the system state: `bench-baseline` writes the context for you.

## Configuration

Set `BENCH_DIR` to write results somewhere else:

```fish
set -gx BENCH_DIR /data/bench
```

The script only sets a default when `BENCH_DIR` is not already defined, so a
value in `~/.config/fish/conf.d/` or `config.fish` is kept.

## Portability notes

- Linux only; relies on `/proc`, `sysfs`, `sensors` and optional desktop tools.
- `bench-run` works non-interactively: it never blocks on a password prompt and
  records `nan` when sudo credentials or tools are missing.
- `bench-context` guards the optional tools (`inxi`, `scxctl`,
  `powerprofilesctl`, `cpupower`, `sensors`, `systemd-analyze`) with `type -q`
  and omits their files when missing. `dmidecode` and `btrfs` are not guarded:
  without a fresh sudo timestamp `dmidecode-memory.txt` holds only the error
  text (and `bench-context` prints `! dmidecode returned no data`); without
  `btrfs-progs`, `btrfs.txt` from `bench-baseline` holds the shell error text.
- `bench-mangohud` expects a MangoHud CSV with `fps` and `frametime` columns
  (frametime in ms), e.g. written through `output_file=` in MangoHud.conf.
- The CSV column `dir` carries the expected direction (`higher` or `lower`) and
  is what `bench-compare` uses for its verdict.

### Status and provenance

This repository is a packaging of the internal fish helper `bench.fish` v11.4
(2026-12-28), originally written for an Arch/CachyOS desktop. Versions:
v11.1 latency as max over all cyclictest threads, v11.2 `bench-spread` and
`dmidecode` warning, v11.3 interactive sudo renewal, v11.4 `-D` option and
`bench-mangohud`. The script logic is unchanged from v11.4; user-facing text
was translated to English and install/CI files were added. Note that the
output wording of `bench-compare` / `bench-spread` changed (`better`/`worse`,
`assessment`, `spread`) for anything that parses those strings. It has not
been exercised on every distribution or tool version — validate with one quick
run (`bench-run -q -t smoke`) on a new machine.

## License

MIT — see `LICENSE`.
