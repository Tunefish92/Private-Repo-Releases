# Chanvas

[![Newest release](https://img.shields.io/github/v/release/Tunefish92/Private-Repo-Releases?filter=chanvas-*&label=newest&color=1f9d63)](https://github.com/Tunefish92/Private-Repo-Releases/releases?q=chanvas&expanded=true)

A read-only reader for the boards of 4chan, made for the phone: your boards as tabs, every thread's pictures and
videos as a gallery, and a viewer to swipe through them. Chanvas is not affiliated with 4chan. Everything it shows
comes from 4chan's public API, and every board and thread links back to 4chan.org.

- **Your boards**, added in Settings by their name (`g` or `/g/`), each as a tab of its own colour. Threads with the
  newest post first, two to a row, the board's archive in the same list and clearly marked.
- **A filter and favourites for each board**: titles that hide a thread, and titles that keep it at the top.
- **Pictures in full**: every picture in a post is the file itself in full resolution, as wide as the post.
- **Gallery and viewer**: a thread opens as a grid of its files in full resolution, the newest first, in three sizes:
  three or two to a row, or whole pictures one to a row. The viewer fills the app, swipes sideways and up or down in
  the same order, zooms, has a strip of thumbnails and its own video player.
- **Saving**: a long press on a file downloads it into `Download/Chanvas`, opens the original, copies its link or
  shares it.
- **Polite to 4chan**: at most one request a second, and threads refreshed at most every ten seconds, as 4chan's
  API rules ask.
- Dark and light theme, German and English.

## Downloads

All files are on the [releases page](https://github.com/Tunefish92/Private-Repo-Releases/releases?q=chanvas&expanded=true)
(tags `chanvas-v<version>`). Each release has:

| File | What it is |
|---|---|
| `Chanvas-<version>.apk` | The app for Android phones |
| `latest.json` | Version, size and SHA-256 of the APK, read by the app to update itself |

[`latest.json`](latest.json) in this folder always names the newest release.

## Android

Install `Chanvas-<version>.apk` from the newest release; Android asks once to allow installing from your browser
or file manager. No account and no server are needed: the app reads 4chan directly.

**Updates come by themselves** (from version 0.4.0 on): the app reads `latest.json` here when it starts, every six
hours and when you come back to it. A newer version opens a window with Install; Settings › About has "Check for
updates" as well. The app downloads the APK, checks its size and SHA-256, and hands it to Android's installer. The
first time, Android asks you to allow installing from Chanvas. An app older than 0.4.0 has to be replaced by hand
once.

**Your boards outlast a reinstall** (from version 0.5.0 on): boards, filters, favourites and settings are kept in
`Download/Chanvas/Chanvas-backup.json`, which stays when the app is uninstalled, and in Android's own backup. After
a reinstall, the start page offers "Restore from a file": choose `Chanvas-backup.json`.
