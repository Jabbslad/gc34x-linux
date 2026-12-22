# Recovery and uninstall

**If you cannot get to the normal boot menu without this GPU, do not arm the trial.** Have a host-connected keyboard, display, a tested independent remote login and your disk recovery credentials. A hardware lock can stop networking as well. This is a hardware-specific workaround, not a recovery guarantee.

If the AMD desktop starts but the GPU is unavailable, check `journalctl -b -u gc34x-init.service` and `sudo cat /run/gc34x/desktop`. An `amd-only` result means the preflight refused initialization before hardware changes. Save work and use cold recovery; do not hot-plug, retry initialization or load NVIDIA from that session. A missing desktop receipt after a failed boot is not permission to bypass the gate.

## Cancel before boot

```bash
sudo gc34x-boot status
sudo gc34x-boot undo
```

The helper clears only its own pending `LoaderEntryOneShot`. It will not replace another one-shot request. It restores the original menu only if the current file is byte-identical to the menu it staged or promoted. The backup directory is `/var/lib/gc34x-boot/` (root-only). After undo it is archived with a `saved-` suffix. **Do not post these files.** They include your original boot arguments.

## Single-entry recovery

If you explicitly used **single-entry integration**, the ordinary `linux-omarchy` entry itself now runs GC34X initialization. The separate-entry directions below no longer apply. If the host is responsive, use an independent console or onboard SSH, save any needed evidence, then run `sudo gc34x-boot status` and `sudo gc34x-boot undo`. With an unchanged menu and drop-in this restores the clean menu and removes the extra Limine arguments from future generation. It does not reset hardware; use a full cold power cycle as described below.

If you cannot log in, use a keyboard and host-connected screen. With the dock unpowered, use Limine's one-time entry editor on **Omarchy → linux-omarchy** to remove only the appended suffix starting at `gc34x.enable=1` and ending at `systemd.wants=gc34x-init.service`. Leave all earlier arguments, including disk unlock, root and resume settings, intact. Boot that edited entry, then undo the persistent integration. If the menu has drifted or the editor is unavailable, use trusted rescue media. Compare the current ESP menu to `/var/lib/gc34x-boot/{original,native}` on the installed root, preserve newer entries and UKI hashes, and remove only the GC34X suffix and matching `/etc/limine-entry-tool.d/00-gc34x.conf`. Never restore an obsolete image hash over a newer kernel.

## If the desktop does not come up (separate entry)

1. If the machine is responsive, use the onboard management connection or another virtual terminal. `journalctl -b -u gc34x-init.service` shows the stage. Preserve `/run/gc34x/port.csv` and relevant kernel messages privately before reboot if safe. Do not interrogate a GPU already reported lost. Do not issue live link changes, reset, reload NVIDIA or retry the service.
2. Shut down completely. With the host off, disconnect the dock's AC and Thunderbolt cable. Leave it unpowered for at least 60 seconds. A warm reboot may not reset PCIe policy or a wedged controller. If the host is frozen, physical recovery may be necessary and unsaved data can be lost.
3. Boot the host using its integrated graphics. Choose **Omarchy → linux-omarchy**, not `gc34x-gen4`. Limine normally consumes the one-shot on selection; if you promoted, select the ordinary entry manually. No opt-in flag means no generator drop-ins or automatic PCI writes from this project. Check `sudo gc34x-boot status` and use `sudo gc34x-boot undo`.
4. If the menu has since changed, **do not** overwrite it with an old backup. The tool refuses that case. Compare the current file with `/var/lib/gc34x-boot/{original,trial,default}`. Remove only the `# BEGIN gc34x-gen4` through `# END gc34x-gen4` block and restore the previously recorded `default_entry` if it still points at `gc34x-gen4`. Keep unrelated updates, snapshots, hashes and recovery entries. Use trusted recovery media if necessary. Run `undo` again to archive the tracking directory after the project entry is gone.

A boot with no attached GC34X is **not** a supported trial. A normal boot is the fallback. `undo` changes future selection; it cannot unwind a live PCI state or enable a previously blocked service in the running boot. If the trace or the journal suggests a partial write, use cold recovery instead of attempting an inverse write. Never flash a different dock's firmware merely because its bridge chip matches.

## Remove installed files

Return to an ordinary boot **without** `gc34x.enable=1` first. From the same reviewed checkout:

```bash
sudo gc34x-boot undo       # if a trial entry was ever staged
sudo ./install.sh remove
```

Removal checks the installation manifest and refuses to delete edited files, an active trial or a tracked menu. It does not remove other eGPU services, undo existing kernel flags or erase logs and backups. No daemon is kept running after startup. If you have only installed the files and never run `once`, `remove` is sufficient.

## Reporting a problem

Useful details: host, BIOS and kernel versions; NVIDIA driver/GSP and model; dock and host NVM versions; physical link speed/width and Link Control 2 on **both** ends; error flags and approximate timing relative to activity. Separate failure before binding, during driver load, during work and during unload. Redact host names, GPU and Thunderbolt UUIDs, serials, MAC/IP addresses, boot IDs, account names and kernel command lines. Never attach credentials, raw boot backups or an unreviewed NVIDIA bug report.
