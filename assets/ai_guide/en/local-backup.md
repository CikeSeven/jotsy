---
id: local-backup
title: Local backup
summary: Back up to local folders, SD cards, external drives or sync folders with incremental or encrypted ZIP, auto backups and verification.
features: []
platforms: []
destinations: [local_backup, data_management]
keywords: [local backup, auto backup, folder backup, SD card, external drive, Syncthing, incremental backup, full ZIP, retention, verify integrity, snapshot, restore local backup]
---
Local backup saves your diaries manually or automatically to a folder you choose — on the device, an SD card, an external drive, or a folder synced by Syncthing, Nextcloud or iCloud Drive — with no cloud account required and no 50 MB cap on automatic backups.

## Where
Settings → Data Management → **Local backup**.

## Adding backup folders
- Tap "Add location" to pick a folder. You can keep multiple locations as long as they don't point to the same physical folder (drive roots, the app's own data folder or its subfolders, and the app install folder aren't allowed).
- **Android**: uses persistent system folder permission (SAF), working with Android 11+ scoped storage, SD cards and external drives; if permission lapses, the page offers a one-tap re-select.
- **Windows / Linux**: picks a local folder, checks free disk space before writing (keeping at least 100 MiB free by default), and can open the folder in your file manager.

## Backup modes and automatic schedules
Each location has its own mode and schedule:
- **Deduplicated incremental** (default): uses the same format as Cloud backup, storing each media file only once by content hash for fast, compact runs; any historical snapshot can also be exported as a standalone full ZIP.
- **Full ZIP**: writes a standalone `jotsy_backup_YYYYMMDD_HHMMSS.zip` (optional AES-256 encryption) that can be restored on any device via "Import Data".
- **Automatic backup**: toggled per location on a schedule (on changes, daily, weekly or monthly) for either incremental or full ZIP mode; runs silently and skips when nothing changed.
- **Retention and pruning**: keep the latest 10, 30, 100 or all backups; full ZIP pruning only removes Jotsy-named backup ZIPs and never touches your other files in that folder.

## Verification and restore
- **Verify integrity**: streams through a full ZIP to verify every entry and check that all referenced diary media and backgrounds are present; for incremental snapshots, reads the real index and verifies hashes and every referenced media pack.
- **Restore**: pick a backup in Local backup to run the usual read-only preview first, then choose Merge, Overwrite existing diaries, or Overwrite all data (with the overwrite warning and countdown).

## Notes
- Local backup paths, folder permissions, schedules and remembered encryption passwords stay on this device only and aren't exported in backups or synced over LAN.
- Forgotten encryption passwords can't be recovered.
- Only you can run backups, checks and restores; the AI assistant can open the Local backup page for you.
