# Hardware, boot sequence and trial

## Reference machine

| Component | Observed configuration |
|---|---|
| Host | Minisforum MS-S1 MAX, AMD Ryzen AI Max+ 395 (Strix Halo), Radeon 8060S, 128 GB RAM |
| Board / BIOS | SHWSA / 1.13, 13 October 2026. **Not the P495 BIOS** |
| Host router | Intel JHL9580 Barlow Ridge, NVM `61.83` |
| Enclosure | ASUS ROG XG Mobile 2025 GC34X, original supplied cable, rear 80 Gb/s connection, route `0-3` |
| Accessory router | Intel JHL9480, PCI `8086:5786`, rev 85, NVM `59.c2` |
| GPU | GeForce RTX 5090 **Laptop** 24 GB, GB203M, `10de:2c18`, subsystem `1043:225b`, VBIOS `98.03.75.00.19` |
| Software | Omarchy / Arch Linux, `7.3.6-17-omarchy`, stock NVIDIA open/GSP `620.85.02`, systemd 262, Limine 12.11.3, UKI |

The observed PCI chain is `00:03.2 → 66:00.0 → 67:03.0 → 94:00.0 → 95:00.0 → 96:00.0` in domain 0000. The GPU's sibling is HDA `96:00.1`, `10de:22e9`. The AMD driver is at `be:00.0`. This is a fixed reference profile, **not device discovery by PCI ID alone**. Version and address drift are reasons to stop. Do not copy offsets, firmware, port names or PCI addresses to another system without independently checking its topology. Do not simply remove the checks.

## Why two separate operations?

### 1. Restore a usable BAR aperture

One symptom on the reference boot was a 32 GiB BAR1 request, with no assigned address, disabled prefetchable window on the GPU-facing port and no I/O window. BAR0 and audio BAR0 were already assigned. The hardware still advertised the size through ReBAR and the length of `resource1` even though the kernel's `resource` table showed zeroes for BARs 1, 3 and 5.

With **both functions unbound**, memory and I/O decoding and bus mastering disabled, the tool checks the endpoint's exact ReBAR layout and current size. Only this known unassigned case can take the resize path. The size field at `0x13d` changes from index `0x0f` to `0x0e` (32 to 16 GiB) under mask `0x3f`; the full control word is read back. This changes CPU-visible mapping size, **not** installed VRAM. A previously valid 16 GiB layout skips this operation. A different layout is not automatically “fixed”.

Only the dock branch rooted at `67:03.0` is removed; the rescan is issued to parent bus `67`, not all PCI buses. This is disruptive and can trigger udev. The old device's match override disappears on removal. No peripheral or storage dependency on the dock is acceptable. The tool does not assume sampling coverage through rediscovery. It repeats identity and driver checks and validates the hardware bases, sizes, alignment and containment through all five bridge windows:

| Region | Required size |
|---|---:|
| GPU BAR0 | 64 MiB |
| GPU BAR1 | 16 GiB |
| GPU BAR3 | 32 MiB |
| GPU BAR5 | 128 bytes of I/O |
| Audio BAR0 | 16 KiB |

### 2. Avoid the observed speed-renegotiation trigger

This path requires a link **already at Gen 4 ×4**, not training. The service will not try to bring a slower link up. It changes only PCI Express **Link Control 2** target-generation bits 3:0 and HASD bit 5 (mask `0x002f`, value `0x0024`). This is **not** Link Control's retrain bit. The PCIe capability is resolved by pciutils separately for each function.

| Device | Expected initial word | Verified requested word |
|---|---|---|
| JHL9480 downstream port | `0044` | `0064` (bit 6 preserved) |
| GPU function 0 | `0005` | `0024` |

The initial values are not proof of conflicting negotiated speeds: a Gen 5-capable GPU can pair with a Gen 4 bridge. Both observed readbacks after the intervention were 16 GT/s and `SpeedDis+`. These fields are implementation-dependent. HASD is not a guarantee against software requests or link recovery. If a write is ignored or the driver changes it, the tool stops; it does not force the setting again.

The port observer checks every ~50 ms through policy changes and driver startup. It refuses training, any change from the reference port status `3044`, a new bridge error, gaps over 250 ms or stale data during setup. It is not a permanent daemon. Software polling cannot detect every transient. The hardware's existing **masked** Advisory Non-Fatal bit (`0x2000`) on non-bridge functions is distinguished from BadTLP, replay or malformed-transaction faults. The immediate bridge must be clean; the GPU must be clean after binding. A masked sticky bit can hide repetitions. No AER registers are cleared.

## Boot prerequisites

- Use a local keyboard and display on the host iGPU and independently tested remote access through **onboard networking**. Know how to unlock an encrypted disk manually. Have rescue media available. Do not use the dock for the boot display, input devices, network or mounted storage. Keep it powered and connected to the same port for the whole trial. No hot-unplug.
- The tested system already used `pcie_port_pm=off`, `pcie_aspm.policy=performance`, `thunderbolt.clx=0`, `iommu=pt` and NVIDIA runtime D3 disabled. They were **not sufficient on their own**. The first four are required by this profile. Nothing here changes them. Do not enable IOMMU passthrough or disable security features on another machine just to pass these checks. Thunderbolt DMA and physical access have security implications.
- Confirm there is no early NVIDIA module load in the initramfs or any vendor user service/container that explicitly loads it. A modprobe blacklist is not an absolute prohibition. The systemd generator orders `display-manager`, `greetd`, `ollama`, `nvidia-persistenced` and `nvidia-powerd` behind `gc34x-init.service` only when `gc34x.enable=1` is present. Audit other GPU clients separately. This project will not kill them.
- The adapter only supports the reviewed Limine EFI layout: `/boot` is the ESP, the normal Omarchy leaf uses a BLAKE2b-verified UKI, the numeric default is 2, no sticky last-entry selection, and one-shot selection is supported. Verify with `bootctl status` and `sudo gc34x-boot preview`. The reference machine had Secure Boot off; another setup may ignore the supplied command line. Do not disable Secure Boot for this project.
- `gc34x.enable=1` is the explicit opt-in. The trial entry also masks the legacy `rog-xg-mobile-rebar.service` for this boot only, prevents competing nouveau/Nova loads, delays NVIDIA and HDA alias loads and requests the new oneshot. No change to your installed hotplug script. Only the opt-in entry uses this ordering, whether selected once or promoted. The original boot is still subject to any pre-existing eGPU bug.

## Desktop trial (explicit, optional)

Do the [build and inspection](../README.md) first. Read [recovery](recovery.md) before selecting a trial. Keep the system unchanged between staging and the next boot.

```bash
sudo gc34x-boot preview
sudo gc34x-boot once
sudo gc34x-boot status
```

`once` appends a separately named `gc34x-gen4` entry pointing at the **same** UKI and preserves the normal boot arguments. It sets and reads back Limine's `LoaderEntryOneShot`, not the persistent default. There is no automatic reboot. After saving your work, shut down and cold-start the system. The first re-enumeration may require a full power cycle of the dock. If you did not intend to boot the test entry, select the ordinary Omarchy kernel instead. Never start the initializer manually in a running graphical session.

The experimental boot waits for the dock and repeats the hardware checks. After the policy step it loads the stock NVIDIA modules and creates any missing control and UVM nodes with `nvidia-modprobe` (minor 0 and control minor 255 are distinct). It requests persistence for **this GPU only**, not a PowerMizer change. HDA is loaded late to restore audio device binding. The [headless trial](evidence.md#headless-graphical-boot) verified enumeration, not playback. The diagnostic boot kept HDA and the desktop disabled. The program waits 15 s, then takes three NVML samples at 1 s intervals. It requires Adaptive P8, graphics ≤300 MHz, memory ≤500 MHz, zero replays and Gen 4 ×4. It does not activate a GPU workload. Budget extra time during startup.

After login:

```bash
systemctl status gc34x-init.service --no-pager
journalctl -b -u gc34x-init.service --no-pager
sudo gc34x status
sudo gc34x verify
sudo /usr/local/lib/gc34x/idle-check   # at genuine idle, only on a responsive GPU
```

`verify` checks resources, control readbacks and error flags, not post-login workload stability. `idle-check` expects low clocks and may fail if an application is using the GPU. Review `/run/gc34x/port.csv` before reboot. For a headless setup, check that the Wayland session is active and the expected HDA devices appear in `/proc/asound/cards`. Zero connected monitors is normal in that case. Validate power, controls, recovery and the displays, audio and workloads you rely on **before considering promotion**. Monitor for Xid 79/154, new replay or AER flags, or an unexpected loss of the device. Boot failures do not start an automatic retry.

## Optional default

Only if the one-shot boot **and your own desktop validation** succeeded, `sudo gc34x-boot promote` can make `gc34x-gen4` the Limine default. It requires the unchanged staged menu, same-boot readiness receipt, active service, graphical target, greetd and a fresh `gc34x verify`. It leaves the original entry selectable. This is not part of install or `once`. There is no boot counting or automatic rollback after promotion. **Undo before kernel, driver, firmware or bootloader updates**: the copied entry has a pinned UKI hash and the profile deliberately rejects unknown versions. If unattended recovery matters, do not promote.

## Single-entry mode

Only after a successful trial and promotion, a single-kernel installation with independent recovery can optionally use `sudo gc34x-boot integrate`. This **removes the separate GC34X entry and the normal no-workaround bypass**. It does not reboot. Read [single-entry recovery](recovery.md#single-entry-recovery) first.

- The adapter checks the successful boot receipt, verifies that the current menu is exactly the promoted menu and requires the normal kernel's arguments plus the five opt-in arguments to match the running command line. It restores the original numeric default (2) and changes only the command line under **Omarchy → linux-omarchy**. Existing snapshot and non-Linux entries are not rewritten.
- To retain the flags when Limine regenerates the entry, it adds `/etc/limine-entry-tool.d/00-gc34x.conf` to the default command-line profile. The kernel-specific key **replaces** inherited root arguments on this version. Any future kernel using that default profile also inherits the flags: **undo before installing another kernel or updating the kernel, NVIDIA driver, firmware or bootloader**. Version gates still apply.
- Check `sudo gc34x-boot status` and the menu tree. A matching command line or synthetic test is not a new successful boot. Recheck initialization on the next normal startup. Use `sudo gc34x-boot undo` to restore the saved unmodified menu and remove the matching drop-in. If the menu or drop-in has changed the tool refuses to overwrite external changes.
