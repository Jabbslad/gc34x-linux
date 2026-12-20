# What was measured, and what was not

One physical GC34X and one MS-S1 MAX, Linux with the NVIDIA open kernel modules. The staged diagnostic experiments used a text console. A separate [headless graphical boot](#headless-graphical-boot) tested the packaged integration. All numbers are aggregates or relative times. No device serials, boot images, raw logs or user workloads are required to understand them.

## Failure signature

The GPU-facing Intel port was read approximately every 50 ms: PCIe Link Status, AER Correctable Error Status, AER Uncorrectable Error Status, then Link Status again. These reads bracket a sample; they are not an atomic snapshot. A set status bit can be sticky and is not an event count. Status was never cleared to obtain a clean result. The host did not grant Linux native AER control through ACPI `_OSC`, so an empty kernel AER log was not evidence of a healthy link.

On an idle-spaced context test, relative to launching process nine:

| Approximate time | Downstream port observation |
|---:|---|
| +177 ms | `0x7041`, stable Gen 1 ×4 |
| +227 ms | `0x7843`, training, speed code 3 |
| +277 ms | `0x7844`, training, speed code 4, CE `0x1`, UE zero |
| +327 ms | Still training. CE `0x1101`, UE `0x40000` |
| +1.168 s | NVIDIA Xid 79 appeared in the kernel journal |
| +1.318 s | Last fast sample: still training, same flags |
| +1.399 s | Xid 154 appeared, OS reboot requested |

CE bit 0 (receiver error) was already present. New bits 8 and 12 are replay number rollover and replay timer timeout. UE bit 18 is malformed TLP. A speed code of 4 **with the training bit set** is not a successful Gen 4 link. The prior ten observed upshifts went from the first sampled training state to sampled stable Gen 4 in about 100 ms. The failure spanned more than a second of training observations with no observed successful conclusion. The biggest sampling gap was ~240 ms, after the first error. Journal receipt time is not the physical time of failure.

There was no logged Thunderbolt disconnect. Sampled USB4 lane status before/after matched; some error reporting was disabled. This points to a failure at the internal PCIe transition, not definitive proof against a cable, host, timing, power, firmware or board issue. A separate earlier malformed-TLP event did not produce an Xid. The two events must not be conflated.

## Comparisons

| Test | Setup | Outcome |
|---|---|---|
| A1 | Same CUDA process, 20 short 4 KiB checks | 20/20; one upshift |
| A2 | 20 fresh processes back to back | 20/20; one upshift |
| A3 | Same fresh processes ≥10 s apart with observed idle Gen 1 | Eight passed, ninth caused Xid 79; remaining 11 cancelled |
| B | One temporary NVML maximum-performance hint, no CUDA | 1,198/1,198 in-window polls Gen 4. GPU median 30.45 W vs 9.08 W before. Adaptive restored. |
| C | Same hint across 20 fresh processes, ~10 s apart | 20/20. 4,019/4,019 stable Gen 4 ×4 polls in the required window. About 30 W between jobs. Adaptive restored. |
| D1 | Unbound GPU and HDA in text mode; recover BARs and change both Link Control 2 fields | Assigned windows verified; 400/400 stable polls over ~20 s before binding. |
| D2 | Stock driver, persistence, no performance hint | Both fields survived module loading. 1,190/1,190 stable Gen 4 ×4 polls during one minute, all 20 management samples Adaptive P8. Median 8.22 W, graphics 180 MHz and memory 405 MHz (medians). |
| D3 | Adaptive, 20 distinct 4 KiB checks ~10 s apart | 20/20, all 4,190 polls stable Gen 4 ×4; P5 at +3 s and P8 by +6 s on every cycle. Median 8.13 W at +9 s. The strict boost observation criterion **did not pass**. |
| D4 | Longer active measurements, byte-checked transfers and BF16 computation | Power cycles and transfer phases passed; **30-minute validation incomplete**. |

D2 had an instrumentation interruption between module loading and NVML measurement: the control device node was missing on the text console. It was provisioned without reloading the driver. The observer segments were separate. D3's short jobs lasted ~233–406 ms. Some samples captured P0 and others captured clocks over 1 GHz, but not on the same reading. The later test sampled while each client was actively computing instead of changing D3's decision criteria.

## Longer validation (D4)

- **10 minutes, 30 fresh processes.** Eight-second work slots with idle gaps. All 30 cycles had an in-work P0 sample over 1 GHz followed by low-clock P8. Per-cycle peak clocks 2,377–2,430 MHz. Peak sampled GPU power 148.34 W and temperature 73 °C. 81,344 BF16-input / FP32-output 4096³ GEMMs, with 7,680 CPU reference scalar checks (spot checks, not exhaustive verification).
- **Five minutes, pinned transfers.** 9,554 synchronous 64 MiB round trips with sequence/page-specific stamps, every returned byte compared. **597.125 GiB per direction, zero mismatches.** 5.745 GB/s H2D and 6.154 GB/s D2H using synchronized copy times, excluding checking and pacing. Decimal GB/s; sequential directions, not simultaneous throughput. Both exceed theoretical PCIe Gen 3 ×4 capacity.
- **Sustained compute stopped early.** The supervisor reached its conservative 75 °C cutoff about 15 s into the intended ten minutes of sustained BF16 work. Last progress: 4,408 GEMMs and 480 successful scalar checks. No completion record. The scheduled five-minute recovery phase did not run. This was the experiment's cutoff, not an NVIDIA thermal shutdown. No retry. ~31 s later: P8, 9.94 W, 53.62 °C.
- **Link evidence until stop:** 18,284/18,284 stable Gen 4 ×4 observations; max gap 51.928 ms. No new observed AER flags, replay increases or Xids. Separate post-stop reads matched the baseline controls and error flags. NVIDIA's L0→Recovery count remained 3, not 3 new faults.

## Headless graphical boot

The packaged integration at [`6298cae`](https://github.com/Jabbslad/gc34x-linux/commit/6298cae44728a665364b79693975b7ce4adf305e) ran once via the Limine one-shot entry. No monitors were attached. This tested the boot sequence, not a graphics benchmark or a repeat of D4.

| Stage | Observation |
|---|---|
| Resources | Detected the unassigned 32 GiB BAR1, selected 16 GiB, rediscovered only the dock branch and verified the assignments. |
| Before NVIDIA binding | Link Control 2 changed from `0044` to `0064` on the port and `0005` to `0024` on the GPU. Both readbacks survived login. |
| Port trace | 488/488 polls after rediscovery through initialization: both status reads `3044`, bridge CE/UE zero. Span 24.537 s; longest start-to-start interval 51.056 ms. No claim of coverage across device removal or beyond service exit. |
| Service ordering | Initialization took ~31 s including the idle wait. It finished before Ollama and greetd started. The local Hyprland Wayland session was active with zero outputs, as intended. |
| Delayed HDA | `snd_hda_intel` bound the NVIDIA audio function; ALSA listed it alongside two onboard devices. PipeWire and WirePlumber were active. |
| After login | A separate three-sample idle check read 8.31, 8.31 and 8.91 W, all Adaptive P8 at 180/405 MHz, persistence enabled, Gen 4 ×4 and zero replays. The port and GPU showed no AER errors and the kernel journal showed no Xid at review. |

The entry was then selected as the default. Only the default line changed; the original Omarchy entry remained selectable. This was **one** observed boot, not a second boot via that default. Physical display output, sound playback, inference, repeated boots, suspend/resume and hotplug were not tested by this trial. The diagnostic thermal stop still stands.

## Limits and sources

D used an isolated multi-user boot without HDA, display manager, desktop compositor or inference services. The automated desktop adapter delays HDA and the desktop instead. Those differences, the fixed test order and single sample system matter. The evidence supports a mitigation for the observed trigger, not attribution of the defective component or proof of permanent reliability. The project does not ship an automatic stress test.

- [NVIDIA Xid catalog](https://docs.nvidia.com/deploy/xid-errors/latest/analyzing-xid-catalog.html) — Xid 79 describes loss of access, not a component diagnosis.
- [Linux AER documentation](https://docs.kernel.org/PCI/pcieaer-howto.html) and [Linux PCI register definitions](https://github.com/torvalds/linux/blob/master/include/uapi/linux/pci_regs.h).
- [NVIDIA issue 979, two-end Gen 4 observation](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/979#issuecomment-7249229958) and [separate community implementation](https://github.com/LeileiChui/egpu-workaround). Different hardware and initialization procedures; both are community reports.
- [ASUS GC34X downloads](https://www.asus.com/supportonly/gc34x/helpdesk_download/) and [its VBIOS advisory](https://www.asus.com/support/faq/1056482/). The observed VBIOS already matched the power-related update. The separate dock management update is not a JHL9480 firmware image.
- [Minisforum support](https://www.minisforum.com/pages/product-info) and [Intel's OEM firmware guidance](https://www.intel.com/content/www/us/en/support/articles/000024279/intel-nuc.html). Never cross-flash firmware based solely on a controller name.
