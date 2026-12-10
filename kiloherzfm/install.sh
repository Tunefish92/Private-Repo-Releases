#!/bin/bash
# Installs, updates or rolls back Kiloherz FM on Unraid. The images come from the newest release
# in the public releases repository (github.com/Tunefish92/Private-Repo-Releases, folder
# kiloherzfm); the download is checked against its SHA-256. Before that the script replaces
# itself with the newest version and starts again.
#
#   bash install.sh               # first time: install; later: update (same as "update")
#   bash install.sh update        # back up, load the new images, recreate, check that all data is there
#   bash install.sh rollback      # back to the previous images and the last update backup
#   bash install.sh backup        # full backup now (everything keeps running)
#   bash install.sh snapshots     # list the full backups and the last result
#   bash install.sh verify [N]    # check backup N completely (default: the newest)
#   bash install.sh restore [N]   # put backup N back (default: the newest); accounts stop for it
#   bash install.sh superuser you@example.com   # create or reset the PocketBase superuser
#   PORT=8095 bash install.sh     # another port (remembered for later updates)
#   LOCAL=1 bash install.sh update   # use kiloherzfm-images.tar.gz next to this script instead
#                                    # (a test build), and do not replace the script
#
# Three containers: "kiloherzfm" (the web app, served by Caddy), "kiloherzfm-pocketbase"
# (accounts and synced data) and "kiloherzfm-helper" (import, track titles, song history, app
# updates). Only the web app has a port; it passes /api and /helper on to the other two.
#
# Full backups: every night (03:30, BACKUP_TIME in settings.env) the helper saves everything -
# all accounts, what they sync, devices, shared stations and feeds, settings, the song history -
# as a snapshot to /mnt/user/webserverbackup/kiloherzfm (NIGHTLY=... for another folder) and
# checks it right away. Kept: the newest of each of the last 7 days, 4 weeks and 6 months. Admins
# see the state in the app (Admin > Backup). This script also copies the secrets folder there.
#
# Before an update the accounts backend is stopped and its data folder is saved to
# /mnt/user/appdata/kiloherzfm-backups (the last 5 are kept). If the new version doesn't come up
# or a file is missing afterwards, the script goes back to the previous version by itself.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DATA="${DATA:-/mnt/user/appdata/kiloherzfm}"
SECRETS="${SECRETS:-/mnt/user/appdata/kiloherzfm-secrets}"
BACKUPS="${BACKUPS:-/mnt/user/appdata/kiloherzfm-backups}"
NIGHTLY="${NIGHTLY:-/mnt/user/webserverbackup/kiloherzfm}"
NETWORK="kiloherzfm"
SITE="kiloherzfm"
BACKEND="kiloherzfm-pocketbase"
HELPER="kiloherzfm-helper"
KEEP_BACKUPS=5
# Where the newest release is described (latest.json) and this script is kept.
RELEASES="${RELEASES:-https://raw.githubusercontent.com/Tunefish92/Private-Repo-Releases/main/kiloherzfm}"
# The downloaded images are kept here (only the newest), so a rollback or restore needs no download.
DOWNLOADS="${DOWNLOADS:-$BACKUPS/images}"
LOCAL="${LOCAL:-0}"

# The port: the one given, else the one used last time, else 8093.
GIVEN_PORT="${PORT:-}"
SAVED_PORT="$(cat "$SECRETS/port" 2>/dev/null || true)"
PORT="${GIVEN_PORT:-${SAVED_PORT:-8093}}"

# The server's time zone (Unraid keeps it in ident.cfg), so the nightly backup starts at local time.
TIME_ZONE="${TZ:-$(tr -d '\r' 2>/dev/null </boot/config/ident.cfg | sed -n 's/^timeZone="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' | head -n 1 || true)}"
TIME_ZONE="${TIME_ZONE:-Etc/UTC}"

# The server's LAN address, for the icon and the hints.
SERVER_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") print $(i + 1)}')"
ICON="http://${SERVER_IP}:${PORT}/icon-192.png"

# Prints a step.
step() {
  echo "==> $*"
}

# Stops with a message.
fail() {
  echo "ERROR: $*" >&2
  exit 1
}

# True when a container with this name exists (running or not).
container_exists() {
  docker container inspect "$1" >/dev/null 2>&1
}

# Fetches the description of the newest release into $MANIFEST (once per run).
MANIFEST=""
fetch_manifest() {
  [ -n "$MANIFEST" ] && return 0
  MANIFEST="$(mktemp)"
  curl -fsSL --retry 2 -o "$MANIFEST" "$RELEASES/latest.json" \
    || fail "could not read $RELEASES/latest.json (no internet? LOCAL=1 uses kiloherzfm-images.tar.gz next to this script)"
}

# Prints a field of the manifest: field version, or field server sha256 (a file's field);
# nothing when it is missing.
field() {
  if [ $# -eq 1 ]; then
    sed -n "s/^  \"$1\": \"\([^\"]*\)\".*/\1/p" "$MANIFEST" | head -n 1
  else
    { grep "^  \"$1\": {" "$MANIFEST" || true; } | sed -n "s/.*\"$2\":\"\{0,1\}\([^\",}]*\).*/\1/p" | head -n 1
  fi
}

# Downloads one file of the newest release ($1 = apk, server or install) to $2 and checks its
# size and SHA-256. A file already there with the right checksum is not downloaded again.
download() {
  local what="$1" to="$2" url sum
  url="$(field "$what" url)"
  sum="$(field "$what" sha256)"
  [ -n "$url" ] && [ -n "$sum" ] || fail "the release names no $what file"
  if [ -f "$to" ] && [ "$(sha256sum "$to" | cut -d' ' -f1)" = "$sum" ]; then
    return 0
  fi
  echo "Downloading $url"
  curl -fL --progress-bar --retry 2 -o "$to.partial" "$url" || { rm -f "$to.partial"; fail "the download of $url failed"; }
  if [ "$(sha256sum "$to.partial" | cut -d' ' -f1)" != "$sum" ]; then
    rm -f "$to.partial"
    fail "the download of $url does not match its checksum; nothing was changed"
  fi
  mv -f "$to.partial" "$to"
}

# Replaces this script with the one of the newest release and runs that one instead, with the
# same arguments. Skipped with LOCAL=1 and in the run that was started by the replacing.
self_update() {
  [ "$LOCAL" = "1" ] && return 0
  [ "${KFM_FRESH_SCRIPT:-0}" = "1" ] && return 0
  fetch_manifest
  local sum fresh
  sum="$(field install sha256)"
  [ -n "$sum" ] || return 0
  [ "$(sha256sum "$0" | cut -d' ' -f1)" = "$sum" ] && return 0
  fresh="$(mktemp)"
  download install "$fresh"
  step "A newer install.sh came with release $(field version); starting that one ..."
  if [ -w "$0" ]; then
    # a new file in place of the old one: the running shell keeps reading the old one
    cp "$fresh" "$0.new" && chmod +x "$0.new" && mv -f "$0.new" "$0"
    rm -f "$fresh"
    KFM_FRESH_SCRIPT=1 exec bash "$0" "$@"
  fi
  KFM_FRESH_SCRIPT=1 exec bash "$fresh" "$@"
}

# Finds the images to load and sets IMAGES: the newest release (downloaded and checked), or
# with LOCAL=1 the tarball next to this script. Changes nothing that runs.
IMAGES=""
get_images() {
  [ -n "$IMAGES" ] && return 0
  if [ "$LOCAL" = "1" ]; then
    [ -f "$HERE/kiloherzfm-images.tar.gz" ] || fail "kiloherzfm-images.tar.gz is missing next to install.sh"
    IMAGES="$HERE/kiloherzfm-images.tar.gz"
    return 0
  fi
  fetch_manifest
  mkdir -p "$DOWNLOADS"
  local file
  file="$DOWNLOADS/kiloherzfm-images-$(field version).tar.gz"
  step "Kiloherz FM $(field version) ($(( $(field server size) / 1000000 )) MB) ..."
  download server "$file"
  # only the newest download is kept
  find "$DOWNLOADS" -maxdepth 1 -name 'kiloherzfm-images-*.tar.gz' ! -path "$file" -delete
  IMAGES="$file"
}

# Loads the three images (see get_images).
load_images() {
  get_images
  step "Loading the images (takes a minute) ..."
  docker load -i "$IMAGES"
}

# Creates the network, the data folders and the settings file (once; kept for updates).
prepare() {
  docker network inspect "$NETWORK" >/dev/null 2>&1 || docker network create "$NETWORK" >/dev/null
  mkdir -p "$DATA/pb_data/backups" "$DATA/helper" "$SECRETS" "$NIGHTLY"
  chmod 700 "$SECRETS"
  echo "$PORT" > "$SECRETS/port"
  if [ ! -s "$SECRETS/backup-secret" ]; then
    # What the helper shows the accounts backend to get a backup made: 32 random bytes as hex. Never shown.
    (umask 077 && head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$SECRETS/backup-secret")
  fi
  if [ ! -f "$SECRETS/settings.env" ]; then
    # Readable by root only.
    (umask 077 && cat > "$SECRETS/settings.env" <<'SETTINGS'
# Kiloherz FM settings. After a change: bash install.sh update
# (one NAME=value per line, no quotes)

# 1 = relay stations that only stream over plain HTTP, so they also play in the web app.
STREAM_PROXY=0
# Song history: how many stations are followed at most. 0 = off.
HISTORY_STATIONS=300
# 1 = also list stations from other open sources (refreshed once a day).
EXTRA_SOURCES=1
# Updates for the Android / Android TV app from the newest release in the public releases
# repository (github.com/Tunefish92/Private-Repo-Releases). 0 = off.
APP_UPDATES=1
# When the nightly backup of everything runs (server time, HH:MM).
BACKUP_TIME=03:30
# 1 = "Play this on all devices" plays a station in step; that sound goes through this server.
SYNC_PLAY=1
SETTINGS
    )
  fi
  # The helper runs as the image's "node" user and writes its data folder and the backups
  # (not the copy of the secrets there: that one stays root's).
  docker run --rm --network none --user 0:0 --entrypoint sh \
    -v "$DATA/helper:/data" -v "$NIGHTLY:/backups" kiloherzfm-helper:local \
    -c 'chown -R node:node /data && find /backups -path /backups/secrets -prune -o -exec chown node:node {} +'
}

# (Re)creates the three containers from the :local images.
create_containers() {
  local secret
  secret="$(cat "$SECRETS/backup-secret")"
  docker rm -f "$SITE" "$BACKEND" "$HELPER" >/dev/null 2>&1 || true

  # Accounts and synced data. Known to the web app as "pocketbase".
  docker run -d \
    --name "$BACKEND" \
    --network "$NETWORK" --network-alias pocketbase \
    --restart unless-stopped \
    --security-opt no-new-privileges:true \
    -v "${DATA}/pb_data:/pb/pb_data" \
    -e KFM_BACKUP_SECRET="$secret" \
    --label net.unraid.docker.icon="$ICON" \
    kiloherzfm-pocketbase:local >/dev/null

  # Helper: read-only, no capabilities. Known to the web app as "helper".
  docker run -d \
    --name "$HELPER" \
    --network "$NETWORK" --network-alias helper \
    --restart unless-stopped \
    --read-only --tmpfs /tmp:size=512m \
    --cap-drop ALL --security-opt no-new-privileges:true \
    --env-file "$SECRETS/settings.env" \
    -e KFM_BACKUP_SECRET="$secret" \
    -e BACKUP_DIR=/backups -e PB_BACKUPS=/pb_data/backups \
    -e TZ="$TIME_ZONE" \
    -v "${DATA}/helper:/data" \
    -v "${DATA}/pb_data:/pb_data:ro" \
    -v "${NIGHTLY}:/backups" \
    --label net.unraid.docker.icon="$ICON" \
    kiloherzfm-helper:local >/dev/null

  # The web app: plain HTTP on the port; HTTPS comes from the reverse proxy or tunnel in front.
  docker run -d \
    --name "$SITE" \
    --network "$NETWORK" \
    --restart unless-stopped \
    --security-opt no-new-privileges:true \
    -p "${PORT}:80" \
    -e DOMAIN=":80" \
    --label net.unraid.docker.webui="http://[IP]:[PORT:80]/" \
    --label net.unraid.docker.icon="$ICON" \
    kiloherzfm-web:local >/dev/null
}

# Waits until the web app, the accounts backend and the helper answer (2 minutes at most;
# migrations run at start).
wait_healthy() {
  step "Waiting for Kiloherz FM to start ..."
  for _ in $(seq 1 120); do
    if curl -fsS "http://127.0.0.1:${PORT}/api/health" >/dev/null 2>&1 \
      && curl -fsS "http://127.0.0.1:${PORT}/helper/health" >/dev/null 2>&1 \
      && curl -fsS "http://127.0.0.1:${PORT}/" >/dev/null 2>&1; then
      curl -fsS "http://127.0.0.1:${PORT}/helper/health"
      echo
      return 0
    fi
    sleep 1
  done
  return 1
}

# Runs a shell command as root in a throwaway container (no network) with the data folder at
# /data and the backups at /backups, so it works whoever owns the files.
in_data() {
  mkdir -p "$BACKUPS"
  docker run --rm --network none --user 0:0 --entrypoint sh \
    -v "$DATA:/data" -v "$BACKUPS:/backups" \
    kiloherzfm-pocketbase:local -c "$1"
}

# Lists every file of the accounts data that an update must keep, with its size ("path size").
# The databases and their journals change while the backend runs, so they are checked separately.
snapshot() {
  in_data "cd /data/pb_data && find . -type f ! -name '*.db' ! -name '*.db-wal' ! -name '*.db-shm' ! -path './.*' ! -path './backups/*' -exec stat -c '%n %s' {} + | sort"
}

# Saves the accounts data and the helper's small files while the backend is stopped. Left out: the
# helper's copy of the app (it downloads it again) and the backend's own archives (the full
# backups have them).
backup() {
  local name
  name="kiloherzfm-$(date +%Y%m%d-%H%M%S).tar.gz"
  step "Backing up accounts and data to $BACKUPS/$name ..."
  in_data "cd /data && tar -czf /backups/$name --exclude=./helper/app --exclude=./pb_data/backups . && chmod 600 /backups/$name \
    && ls -1t /backups/kiloherzfm-*.tar.gz | tail -n +$((KEEP_BACKUPS + 1)) | xargs -r rm -f"
  LAST_BACKUP="$name"
}

# Puts a backup back (default: the newest).
restore_backup() {
  local name="${1:-$(ls -1t "$BACKUPS" 2>/dev/null | grep '^kiloherzfm-.*\.tar\.gz$' | head -n 1)}"
  [ -n "$name" ] && [ -f "$BACKUPS/$name" ] || fail "no backup found in $BACKUPS"
  step "Restoring $BACKUPS/$name ..."
  in_data "rm -rf /data/pb_data && mkdir -p /data/pb_data && cd /data && tar -xzf /backups/$name"
}

# Runs the helper's backup command line. In the running helper when there is one; otherwise in a
# throwaway container of its image with the same folders ($1 = "root" runs it as root with the
# accounts data writable, for a restore).
backup_cli() {
  local as="$1"
  shift
  if [ "$as" != "root" ] && [ "$(docker container inspect -f '{{.State.Running}}' "$HELPER" 2>/dev/null)" = "true" ]; then
    docker exec "$HELPER" node backup-cli.mjs "$@"
    return
  fi
  local user=() mode=":ro"
  if [ "$as" = "root" ]; then
    user=(--user 0:0)
    mode=""
  fi
  docker run --rm --network "$NETWORK" "${user[@]}" --tmpfs /tmp:size=512m \
    -e KFM_BACKUP_SECRET="$(cat "$SECRETS/backup-secret")" \
    -e BACKUP_DIR=/backups -e PB_BACKUPS=/pb_data/backups -e TZ="$TIME_ZONE" \
    -v "${DATA}/helper:/data" -v "${DATA}/pb_data:/pb_data${mode}" -v "${NIGHTLY}:/backups" \
    --entrypoint node kiloherzfm-helper:local backup-cli.mjs "$@"
}

# Copies the secrets folder (settings, backup secret, port) next to the
# full backups, readable only by root (through a throwaway container, so it works whoever owns
# the backup folder).
save_secrets() {
  docker run --rm --network none --user 0:0 --entrypoint sh \
    -v "$SECRETS:/secrets:ro" -v "$NIGHTLY:/backups" \
    kiloherzfm-pocketbase:local -c 'mkdir -p /backups/secrets && chmod 700 /backups/secrets && cp -rp /secrets/. /backups/secrets/'
}

# Puts the saved secrets back when the secrets folder lost them (new server, deleted appdata).
restore_secrets() {
  [ -s "$SECRETS/settings.env" ] && return 0
  mkdir -p "$SECRETS"
  chmod 700 "$SECRETS"
  docker run --rm --network none --user 0:0 --entrypoint sh \
    -v "$SECRETS:/secrets" -v "$NIGHTLY:/backups:ro" \
    kiloherzfm-pocketbase:local -c '[ ! -s /backups/secrets/settings.env ] || cp -rp /backups/secrets/. /secrets/'
  [ -s "$SECRETS/settings.env" ] || return 0
  echo "Settings and secrets put back from $NIGHTLY/secrets."
  # The port that was in use comes back with them, unless another one was asked for.
  if [ -z "$GIVEN_PORT" ] && [ -s "$SECRETS/port" ]; then
    PORT="$(cat "$SECRETS/port")"
    ICON="http://${SERVER_IP}:${PORT}/icon-192.png"
  fi
}

# Full backup now, same as "Back up now" in the app's admin page. Nothing has to stop for it.
full_backup() {
  [ "$(docker container inspect -f '{{.State.Running}}' "$HELPER" 2>/dev/null)" = "true" ] || fail "Kiloherz FM isn't running"
  step "Backing up everything to $NIGHTLY ..."
  backup_cli helper run
  save_secrets
}

# Lists the full backups and the last result.
list_snapshots() {
  backup_cli helper list
}

# Checks a full backup completely without touching the data.
verify_snapshot() {
  backup_cli helper verify "${1:-latest}"
}

# Puts a full backup back: a quick copy of the current state first, then the snapshot (checked
# before anything is touched); if Kiloherz FM doesn't come up afterwards, the quick copy goes back in.
restore_snapshot() {
  [ -d "$NIGHTLY/snapshots" ] || fail "no backups in $NIGHTLY"
  # A new server: the images first (the restore runs in one of them), then the saved secrets.
  docker image inspect kiloherzfm-helper:local >/dev/null 2>&1 || load_images
  restore_secrets
  prepare
  LAST_BACKUP=""
  step "Stopping the accounts backend ..."
  docker stop -t 30 "$BACKEND" >/dev/null 2>&1 || true
  trap 'docker start "$BACKEND" >/dev/null 2>&1 || true' EXIT
  if [ -s "$DATA/pb_data/data.db" ]; then
    backup
  fi
  step "Restoring ${1:-the newest backup} from $NIGHTLY ..."
  if ! backup_cli root restore "${1:-latest}" /pb_data; then
    echo "Restore failed; the data is unchanged." >&2
    exit 1
  fi
  trap - EXIT
  prepare
  create_containers
  if ! wait_healthy; then
    echo "Kiloherz FM doesn't start with the restored data (docker logs $BACKEND shows why)." >&2
    if [ -n "$LAST_BACKUP" ]; then
      docker stop -t 30 "$BACKEND" >/dev/null 2>&1 || true
      restore_backup "$LAST_BACKUP"
      docker start "$BACKEND" >/dev/null
      wait_healthy && echo "Back on the data from before the restore."
    fi
    exit 1
  fi
  echo "Restored.${LAST_BACKUP:+ The data from before is in $BACKUPS/$LAST_BACKUP.}"
}

# Goes back to the images saved as :previous and the newest backup.
rollback() {
  docker image inspect kiloherzfm-web:previous >/dev/null 2>&1 || fail "there is no previous version to go back to"
  step "Going back to the previous version ..."
  docker rm -f "$SITE" "$BACKEND" "$HELPER" >/dev/null 2>&1 || true
  # The known-good images first: the restore below runs in a container of one of them.
  for image in web pocketbase helper; do
    docker tag "kiloherzfm-$image:previous" "kiloherzfm-$image:local"
  done
  restore_backup "${1:-}"
  prepare
  create_containers
  wait_healthy || fail "the previous version doesn't start either - see: docker logs $BACKEND"
  echo "Back on the previous version; the data is as it was before the update."
}

# Creates or resets the PocketBase superuser (the login for http://<server>:<port>/_/).
# The password is asked for and never shown.
superuser() {
  local email="${1:-}" password again
  [ -n "$email" ] || fail "say which email: bash $0 superuser you@example.com"
  container_exists "$BACKEND" || fail "Kiloherz FM isn't installed yet"
  read -r -s -p "Password for $email (at least 10 characters): " password
  echo
  read -r -s -p "Once more: " again
  echo
  [ "$password" = "$again" ] || fail "the two passwords differ"
  [ "${#password}" -ge 10 ] || fail "the password is too short"
  docker exec "$BACKEND" /pb/pocketbase superuser upsert "$email" "$password" --dir=/pb/pb_data >/dev/null \
    || fail "PocketBase refused (docker logs $BACKEND shows why)"
  echo "Superuser $email is set. Sign in at http://${SERVER_IP}:${PORT}/_/"
}

# Prints where the app is and what is still to do.
summary() {
  echo
  echo "Done. Kiloherz FM runs at http://${SERVER_IP}:${PORT} and shows up in the Docker tab."
  if grep -q '^APP_UPDATE_TOKEN=.' "$SECRETS/settings.env" 2>/dev/null; then
    echo "App updates no longer need a GitHub token: delete the APP_UPDATE_TOKEN and APP_UPDATE_REPO"
    echo "  lines from $SECRETS/settings.env and revoke the token on GitHub."
  fi
  echo "Backups: every night into $NIGHTLY, state in the app under Admin > Backup."
  echo "First admin: bash $0 superuser you@example.com   (then see README.txt, \"First start\")"
  echo "Phones and the Android app need an address they can reach, for example a Cloudflare"
  echo "Tunnel or reverse proxy pointing to http://${SERVER_IP}:${PORT}"
}

# First installation.
install() {
  if ss -ltn 2>/dev/null | grep -q ":${PORT} "; then
    fail "port ${PORT} is already used. Start again with another one, e.g.: PORT=8095 bash $0"
  fi
  load_images
  step "Network, data folders and settings ..."
  prepare
  step "Creating the containers ..."
  create_containers
  wait_healthy || fail "Kiloherz FM didn't start - see: docker logs $SITE, $BACKEND, $HELPER"
  save_secrets
  summary
}

# Update: backup, new images, recreate, check the data; back to the previous version on trouble.
update() {
  local before after missing
  [ -s "$DATA/pb_data/data.db" ] || fail "no database in $DATA/pb_data - nothing to update (use: bash $0 install)"
  # the download first: while it runs, or if it fails, everything keeps running
  get_images

  step "Stopping the accounts backend (closes the database cleanly) ..."
  docker stop -t 30 "$BACKEND" >/dev/null 2>&1 || true
  # Anything failing before the new version runs: start the old backend again and stop here.
  trap 'echo "Update stopped; the old version keeps running." >&2; docker start "$BACKEND" >/dev/null 2>&1 || true' ERR
  before="$(snapshot)"
  backup

  # Keep the running version for a rollback.
  for image in web pocketbase helper; do
    docker image inspect "kiloherzfm-$image:local" >/dev/null 2>&1 && docker tag "kiloherzfm-$image:local" "kiloherzfm-$image:previous"
  done

  load_images
  prepare
  trap - ERR
  step "Recreating the containers with the new version ..."
  create_containers
  if ! wait_healthy; then
    echo "The new version doesn't start (docker logs $BACKEND shows why)." >&2
    docker logs --tail 30 "$BACKEND" >&2 || true
    rollback "$LAST_BACKUP"
    exit 1
  fi

  step "Checking that all data is still there ..."
  after="$(snapshot)"
  missing="$(comm -23 <(echo "$before") <(echo "$after"))"
  if [ -n "$missing" ] || [ ! -s "$DATA/pb_data/data.db" ]; then
    echo "Files missing or changed after the update:" >&2
    echo "${missing:-pb_data/data.db}" >&2
    rollback "$LAST_BACKUP"
    exit 1
  fi
  echo "All $(echo "$before" | grep -c . || true) files are still there, the database is in place."
  save_secrets
  summary
}

MODE="${1:-}"
if [ -z "$MODE" ]; then
  if container_exists "$SITE" || [ -s "$DATA/pb_data/data.db" ]; then
    MODE="update"
  else
    MODE="install"
  fi
fi

# A newer script from the releases comes first: it may load the images differently.
case "$MODE" in
  install | update | restore) self_update "$@" ;;
esac

case "$MODE" in
  install) install ;;
  update) update ;;
  rollback) rollback ;;
  backup) full_backup ;;
  snapshots) list_snapshots ;;
  verify) verify_snapshot "${2:-}" ;;
  restore) restore_snapshot "${2:-}" ;;
  superuser) superuser "${2:-}" ;;
  *) fail "unknown mode '$MODE' (install, update, rollback, backup, snapshots, verify, restore or superuser)" ;;
esac

# Free the space of replaced images (the :previous ones stay for a rollback).
docker image prune -f >/dev/null 2>&1 || true
