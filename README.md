# Private Repo Releases

Downloads for apps whose source code is private. Each app has its own folder here and its own releases: the
finished Android apps, server images and install scripts, ready to use. The source stays in the app's own,
private repository; its build publishes every release here.

## Apps

| App | What it is | Newest release | Downloads |
|---|---|---|---|
| **[Kiloherz FM](kiloherzfm/)** | Web radio and public-domain audiobooks for phone, desktop and TV, self-hosted | [![Kiloherz FM](https://img.shields.io/github/v/release/Tunefish92/Private-Repo-Releases?filter=kiloherzfm-*&label=&color=6c5ce7)](https://github.com/Tunefish92/Private-Repo-Releases/releases?q=kiloherzfm&expanded=true) | Android / Android TV app, server for Unraid |
| **[Chanvas](chanvas/)** | Read-only reader for 4chan boards with gallery, swipe viewer, filters and favourites; not affiliated with 4chan | [![Chanvas](https://img.shields.io/github/v/release/Tunefish92/Private-Repo-Releases?filter=chanvas-*&label=&color=1f9d63)](https://github.com/Tunefish92/Private-Repo-Releases/releases?q=chanvas&expanded=true) | Android app |

## How it is laid out

```
<app>/
  README.md      what the app is, how to install and update it
  latest.json    the newest release: version, and for each file its address, size and SHA-256
  install.sh     the server's install and update script, where the app has one
```

- **Releases** are tagged `<app>-v<version>`, for example `kiloherzfm-v0.7.5`, so every app's releases stay apart
  in the one list. Filter the [releases page](https://github.com/Tunefish92/Private-Repo-Releases/releases) by
  the app's name to see only its own.
- **`<app>/latest.json`** always names the newest release of that app. Apps that update themselves read this file,
  so they need no GitHub account or token:

  ```
  https://raw.githubusercontent.com/Tunefish92/Private-Repo-Releases/main/<app>/latest.json
  ```

- **Every file can be checked.** `latest.json` holds the SHA-256 of each file; the apps and install scripts check
  their downloads against it and throw away anything that does not match. By hand:

  ```bash
  sha256sum KiloherzFM-0.7.5.apk     # compare with "sha256" of "apk" in latest.json
  ```

## Adding an app

1. In the app's private repository, create the secret `RELEASES_TOKEN`: a fine-grained personal access token
   (GitHub → Settings → Developer settings → Fine-grained tokens) for this repository only, with
   "Contents: Read and write".
2. Let the app's release build create the release `<app>-v<version>` here with its files, then write
   `<app>/latest.json` last, once every file is uploaded.
3. Add a folder `<app>/` with a `README.md` and a line in the table above.

Everything here is public: no server addresses, keys or other secrets in files or release notes.
