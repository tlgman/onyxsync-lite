# onyxsync-lite

A KOReader plugin for Onyx BOOX e-readers that sends reading progress and reading time to the
Onyx library and statistics. **No Android app to install.**

## Origin

This plugin is inspired by [onyxbooxsync.koplugin](https://github.com/Tukks/onyxbooxsync.koplugin)
by Tukks, who worked out how to reach the Onyx databases. The difference: there is no Android
companion app, everything runs inside KOReader, in Lua.

The original plugin moved to a companion app after running into instability when writing to Onyx
directly from Lua ([issue #1](https://github.com/Tukks/onyxbooxsync.koplugin/issues/1):
intermittent `DeadObjectException` and `FAILED BINDER TRANSACTION`). I did **not** observe this
instability on my **BOOX Go 10.3 Gen 2 Lumi** (Android 15, KOReader v2026.07.2), including a run
of 1000 write and read cycles with a preliminary prototype. This is a short test on a single
device: a frozen or killed Onyx service and long-term use have not been specifically tested.

## Features

- Updates progress, status (reading, finished) and last read date.
- Copies the time spent on each page from KOReader statistics, without duplicates.
- Syncs every 5 pages, when a book is closed, on suspend and at the end of a book.
- Syncs a folder and its subfolders on demand.

It never resets a book to "unread", and a folder sync does not overwrite a more recent reading
already known by Onyx.

## Installation

1. Download `onyxsync-lite.koplugin.zip` from the
   [latest release](https://github.com/tlgman/onyxsync-lite/releases/latest).
2. Unzip it into `koreader/plugins/` on the e-reader.
3. Restart KOReader.

### Install from a computer over USB

This method requires **USB debugging to be enabled** on the e-reader (Android developer options),
and [ADB](https://developer.android.com/tools/releases/platform-tools) on the computer. Plug the
e-reader in, accept the debugging prompt on its screen, then run from a clone of this repository:

```sh
./install.sh --restart     # Linux, macOS
```

```powershell
./install.ps1 -Restart     # Windows (PowerShell)
```

If BOOX has frozen KOReader, the script cannot restart it: open it on the e-reader.

The menu is in **Tools → Synchro Onyx** (the interface is currently in French only). The KOReader
statistics plugin must be enabled to sync reading time. Disable `onyxbooxsync` if it is installed.

| Menu entry | Meaning |
|---|---|
| Synchronisation automatique | Automatic sync |
| Synchroniser ce livre | Sync this book |
| Recopier tout l'historique de ce livre | Copy this book's whole history again |
| Synchroniser ce dossier et ses sous-dossiers | Sync this folder and its subfolders |
| Voir le journal des erreurs | Show the error log |

## Troubleshooting

Open the error log from the menu (file `koreader/onyxsync-lite/errors.log`).
A book that is not in the Onyx library is not synced.

## Limitations

- Tested on one device only: BOOX Go 10.3 Gen 2 Lumi.
- For a folder sync, the read date is the one of the KOReader sidecar file (`.sdr`).
- The Onyx databases are not a public interface: a BOOX update may change them.

## Development

```sh
luajit tests/test.lua   # or: pandoc lua tests/test.lua
```

The on-device check is in `tests/device/`. To publish a release: bump the version in
`_meta.lua`, commit, then push the `vX.Y.Z` tag.

## License

MIT. See [LICENSE](LICENSE).
