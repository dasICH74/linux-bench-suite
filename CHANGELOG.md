# Changelog

## 11.5 — 2026-12-29

- `bench-run`: boot breakdown metrics `boot_firmware`, `boot_loader`, `boot_kernel`, `boot_initrd`, `boot_userspace` (s, lower); `systemd-analyze.log` saved in the run directory

- Failure path records `nan` for all six boot metrics

- `results.csv` now has 17 metric rows (was 12)

## 11.4 — packaging of 2026-12-28

Source: `bench.fish` v11.4 (PC-Henning, 2026-12-28). Behaviour, metrics, CSV
format, file layout and option semantics are unchanged. Packaging changes only:

- User-facing text remains German; docs and CI messages are English (progress messages, `bench-compare`
  verdicts `better`/`worse`/`same`, `bench-spread` column `spread`,
  `bench-mangohud` messages, comments, help texts)
- Added `README.md`, `PUBLISHING.md`, `install.sh`, `LICENSE`,
  `.github/workflows/syntax-check.yml`, `.gitignore`
- `install.sh` runs `fish --no-execute` before copying and checks optional tools
- install.sh: empty CDPATH assignment quoted (shellcheck SC1007)

Upstream history, as documented in the file header:

- **v11.1** `latency_max` = maximum across all cyclictest threads (integer);
  raw output saved as `cyclictest.log`
- **v11.2** `bench-context` warns on an empty `dmidecode` file (missing sudo
  stamp); `bench-spread` reports median/range/spread across N runs
- **v11.3** `bench-run` renews the sudo timestamp interactively itself
  (`sudo -v`), so `cyclictest` no longer silently drops out; non-interactive
  runs only warn
- **v11.4** `-D/--cyclictest-duration` (default 15 s, 5-300, timeout scales
  with it); `bench-mangohud` evaluates MangoHud CSV (avg FPS, 1% Low,
  p99/median frame time)

Known limitations carried over from upstream:

- `stress-ng` bogo-op extraction relies on the field layout of the
  `metrics-brief` output and is validated only against the stress-ng version of
  the original machine
- GPU metrics require an active graphical session; otherwise `nan`
- `bench-run` prints its final table with `column` (util-linux); without it the
  CSV is not printed as a table (the file is still written)
- `bench-baseline` writes `btrfs.txt` unconditionally; without `btrfs-progs`
  the file contains only the shell error text

