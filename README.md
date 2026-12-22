# GC34X Linux · ROG XG Mobile (2025)

**A Linux boot-time workaround for a GPU falling off the PCIe bus on the Minisforum MS-S1 MAX and ASUS GC34X RTX 5090 Laptop GPU.** The goal is to keep the *internal* GPU link at PCIe Gen 4 ×4 while letting the GPU itself idle normally at P8.

> **Experimental, one hardware combination.** The packaged integration completed [one headless Omarchy graphical boot](docs/evidence.md#headless-graphical-boot) on the reference machine. Hyprland started, NVIDIA audio enumerated, and the GPU idled at Gen 4 ×4 in P8. This does not establish display output, audio playback or long-term stability. An incorrect PCI write, rescan or failed driver load can hang the computer or remove a display. No hotplug, suspend or general-purpose eGPU support is claimed. Read [recovery](docs/recovery.md) first.

## What failed

Two different problems looked like “NVIDIA doesn't work”:

1. **At boot:** the GPU requested a 32 GiB BAR1 mapping. The kernel could not assign the required bridge windows. BAR1, BAR3 and BAR5 were unassigned; the driver reported `BAR1 is 0M`.
2. **At runtime, even after fixing BAR1:** the GPU could run CUDA but sometimes disappeared on a later launch. A trace caught the GPU-facing JHL9480 port still training with a Gen 4 speed code, new PCIe replay errors and a malformed transaction, followed by NVIDIA **Xid 79** and **154**.

```text
MS-S1 MAX (Ryzen AI Max+ 395)                 ROG XG Mobile GC34X
┌────────────────────────────┐               ┌───────────────────────────────┐
│ AMD root → Intel JHL9580   │── USB4 v2 ──→│ Intel JHL9480 → RTX 5090     │
│             host router    │   80 Gb/s     │         PCIe Gen 4 ×4         │
└────────────────────────────┘               └───────────────┬───────────────┘
                                           policy applies here, at both ends
```

The motherboard's physical expansion-slot speed is not this link. Nor is the virtual tunnel port's nominal PCIe generation a measurement of USB4 throughput.

## What worked in the diagnostic boot

| Condition | Idle GPU power¹ | Observation |
|---|---:|---|
| Adaptive, normal speed changes | ~9 W | Eight spaced contexts passed; launch 9 lost the GPU |
| Prefer maximum performance | ~30 W | Gen 4 held, 20/20 passed, GPU stayed at P0 |
| Two-ended Gen 4 policy, Adaptive | ~8.2 W | Gen 4 held at P8, 20/20 passed; low clocks again by each +6 s sample |
| Longer validation, same policy | — | 30/30 boost/idle cycles; 597.125 GiB verified **each way**; **stopped early** at the test's 75 °C limit |

¹ GPU readings, not wall power. Boots, display state and workloads differed. No guarantee of reliability or a particular power saving. [Measurements, negative results and sources](docs/evidence.md).

The workaround avoids a suspected trigger; it does not repair firmware or establish which chip is at fault. It neither locks GPU clocks nor reduces the link to Gen 3. It does **not** disable GSP, disable the IOMMU, clear error registers, force a retrain, unbind a live GPU or patch NVIDIA's driver.

## Start with inspection, not installation

The **write path is deliberately limited** to one [hardware and boot profile](docs/integration.md). The tool detects either rear Thunderbolt 5 socket and accepts only its reviewed PCI chain. The AMD USB4 ports are not supported. If it doesn't match, use this as a reference, **not** a script to force onto your device.

```bash
git clone https://github.com/Jabbslad/gc34x-linux.git
cd gc34x-linux
# Read the scripts before running privileged commands.
make test                    # synthetic PCI/EFI fixtures; run as a normal user
sudo ./src/gc34x check-modules  # check module builds against the running kernel
sudo ./src/gc34x status         # read-only inventory; no NVML or driver load
```

`status` prints the two link registers plus hardware error status and BAR ranges. `verify` is a stricter, read-only check for an already-initialized GPU. Neither command changes PCI settings. Do not query an already lost GPU. On unfamiliar hardware the tool refuses the profile rather than guessing a different device.

## Boot integration

Prerequisites: Arch/Omarchy with the reference hardware and [compatible kernel modules](docs/integration.md#kernel-compatibility), Bash, GNU core utilities, util-linux, pciutils, systemd/udev, kmod, the matching NVIDIA utilities, a C compiler and Make. Tests require Bubblewrap and unprivileged user namespaces. `make` also needs a recent NVIDIA `nvml.h` with the PowerMizer API and `libnvidia-ml.so` (default include path `/opt/cuda/include`; override `NVML_INCLUDE`).

```bash
make
make test
sudo ./install.sh install
sudo /usr/local/sbin/gc34x-boot preview
```

**Stop here to review.** Installation places inert, checksum-tracked files on disk. It does not activate the service, select a boot, change firmware or touch the live link. The generator is inactive without the opt-in kernel argument. No user login hook or timer is installed.

[One-shot trial, verification and optional promotion →](docs/integration.md) · [Upgrade an existing installation →](docs/integration.md#in-place-runtime-upgrade) · [Cancel, roll back and uninstall →](docs/recovery.md)

In the experimental entry the sequence is:

1. Keep the existing initializer and NVIDIA/audio autoload out of the way. Gate the display manager and known GPU clients behind the boot service.
2. Check identity, topology, binding, BARs, error status and **already stable** Gen 4 ×4. Repair the exact unassigned 32 GiB layout only if needed.
3. Set Target Link Speed and Hardware Autonomous Speed Disable (HASD) on the dock port and GPU, **before** NVIDIA binds. Verify each readback with a bounded 50 ms bridge observer.
4. Load stock modules, provision the usual device nodes, enable persistence, then load HDA and recheck. Confirm Adaptive P8 before allowing dependent services to proceed. No post-bind policy writes or automatic retries.

A safe refusal during the initial read-only preflight can admit the host AMD desktop without declaring GPU readiness. The service stays failed and GPU clients remain gated. If isolation cannot be confirmed, or initialization has entered a write phase, the desktop stays blocked. For a separate trial or promoted entry, the ordinary Omarchy entry is the recovery route. The optional [single-entry mode](docs/integration.md#single-entry-mode) instead puts the same flags on `linux-omarchy` and removes the separate entry. In that mode **there is no ordinary unmodified menu entry**. Read the [single-entry recovery instructions](docs/recovery.md#single-entry-recovery) first. Never try to undo a partially configured link live.

## Scope and credit

This project is independent of ASUS, Intel, NVIDIA and Minisforum. The two-ended HASD approach was informed by [mjbrn's report in NVIDIA issue #979](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/979#issuecomment-7249229958) and [LeileiChui's implementation notes](https://github.com/LeileiChui/egpu-workaround). The hardware-specific procedure, checks and results here concern the **GC34X**, not the GC34R or older proprietary XG Mobile connector.
