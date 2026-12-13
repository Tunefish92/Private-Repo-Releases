# Kiloherz FM

[![Newest release](https://img.shields.io/github/v/release/Tunefish92/Private-Repo-Releases?filter=kiloherzfm-*&label=newest&color=6c5ce7)](https://github.com/Tunefish92/Private-Repo-Releases/releases?q=kiloherzfm&expanded=true)

Free web radio from every country and public-domain audiobooks, in one app for phone, desktop and TV. Self-hosted:
your own server keeps the accounts, syncs favourites and positions between your devices, and lets one device
control or play in step with the others.

- **Radio** from the community directory radio-browser.info and other open sources, by country, genre and quality,
  with the current song and each station's songs of the last two weeks.
- **Audiobooks** from LibriVox, plus any audiobook or radio-play podcast feed, with chapters and a shelf that
  remembers where you stopped.
- **Favourites in your own order**, history, your own stations, a sleep timer, a large player, dark and light theme,
  German and English.
- **Accounts and devices**: everything syncs within seconds; see what each device plays, control it from another
  one, or play a station on all of them at the same moment.
- **TV layout** for the Nvidia Shield and other Android TVs, made for the remote, with a screen saver.

## Downloads

All files are on the [releases page](https://github.com/Tunefish92/Private-Repo-Releases/releases?q=kiloherzfm&expanded=true)
(tags `kiloherzfm-v<version>`). Each release has:

| File | What it is |
|---|---|
| `KiloherzFM-<version>.apk` | The app for Android phones and Android TV |
| `kiloherzfm-images-<version>.tar.gz` | The server: three Docker images (web app, accounts, helper) |
| `install.sh` | Installs, updates, backs up and restores the server on Unraid |
| `README.txt` | Everything about the server on Unraid |
| `KiloherzFM.json`, `latest.json` | Version and checksums, read by the app and by `install.sh` |

[`latest.json`](latest.json) in this folder always names the newest release.

## Server on Unraid

In the Unraid terminal (the `>_` icon top right). `install.sh` can live in any folder; these commands use
`/mnt/user/appdata/kiloherzfm-install`:

```bash
mkdir -p /mnt/user/appdata/kiloherzfm-install
cd /mnt/user/appdata/kiloherzfm-install
curl -fsSLO https://raw.githubusercontent.com/Tunefish92/Private-Repo-Releases/main/kiloherzfm/install.sh
bash install.sh
```

The script downloads the newest server images, checks them, and starts Kiloherz FM on port 8093
(`PORT=8095 bash install.sh` for another one). Data lives in `/mnt/user/appdata/kiloherzfm`, nightly backups go to
`/mnt/user/webserverbackup/kiloherzfm`.

**Update:**

```bash
bash /mnt/user/appdata/kiloherzfm-install/install.sh update
```

It first replaces itself with the newest `install.sh`, downloads the newest images (nothing stops while it
downloads, and nothing changes if the download is broken), backs up the data, starts the new version and checks
that every file is still there. If anything is wrong it goes back to the previous version by itself.
`install.sh rollback` does that by hand. The release's `README.txt` has the rest: first admin, backups, restore.

From outside your home network, phones and the Android app need an address they can reach, for example a
Cloudflare Tunnel or a reverse proxy pointing to `http://<unraid-ip>:8093`.

## Android and Android TV

Install `KiloherzFM-<version>.apk` from the newest release. On the Shield, sideload it, for example with the
"Downloader" app or `adb install`. Then enter your server's address under Settings → Server.

**Updates come by themselves:** your server checks this folder every six hours, downloads a new APK, checks it,
and offers it to the installed apps. A window says so, with Install and Cancel; Settings → Update does the same
later. The first time, Android asks you to allow installing from Kiloherz FM.
