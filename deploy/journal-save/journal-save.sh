#!/bin/sh
#
# BeoSuiteLite journal save — keep a boot's logs across a clean reboot
# =====================================================================
# Raspberry Pi OS stores the systemd journal in RAM only (Storage=volatile in
# /usr/lib/systemd/journald.conf.d/40-rpi-volatile-storage.conf), so every
# reboot loses it. journal-save.service runs this script when it is stopped
# during a clean shutdown or reboot (including a watchdog reboot): it copies the
# journal files of the ending boot from /run/log/journal to the SD card, then
# deletes the oldest saved files until all saved boots together fit under the
# size cap. Nothing is written while the system runs. A power cut or a crash
# skips the shutdown, so the logs of that boot are still lost.
#
# Read the saved logs:
#   sudo journalctl --file '/var/log/journal-saved/*/*.journal'             # all saved boots
#   sudo journalctl --directory /var/log/journal-saved/<dir> -u go-librespot # one boot
#
# Overrides (environment, e.g. from /etc/default/journal-save):
#   JOURNAL_SAVE_DIR     target directory               (default /var/log/journal-saved)
#   JOURNAL_SAVE_MAX_KB  cap for all saved boots, in KB (default 65536 = 64 MB)
#   JOURNAL_SAVE_SRC     runtime journal to copy        (default /run/log/journal)

set -u   # deliberately NOT -e: a failing step must never hold up the shutdown

DEST="${JOURNAL_SAVE_DIR:-/var/log/journal-saved}"
MAX_KB="${JOURNAL_SAVE_MAX_KB:-65536}"
SRC="${JOURNAL_SAVE_SRC:-/run/log/journal}"

log() { echo "[journal-save] $*"; }
total_kb() { du -sk "$DEST" 2>/dev/null | cut -f1; }

# Hand the pending entries to the files, then close the active file, so the
# copy is a set of complete, archived journal files.
journalctl --sync 2>/dev/null || true
journalctl --rotate 2>/dev/null || true

boot_id="$(tr -d '-' < /proc/sys/kernel/random/boot_id)"
target="$DEST/$(date +%Y%m%d-%H%M%S)_$boot_id"
if ! mkdir -p "$target"; then
	log "cannot create $target — nothing saved"
	exit 0
fi

n=0
for f in "$SRC"/*/*.journal; do
	[ -e "$f" ] || continue
	cp -a "$f" "$target"/ && n=$((n + 1))
done

# Enforce the cap over all saved boots: delete the oldest journal files first
# (cp -a keeps their modification times), so the ending boot is cut last.
while [ "$(total_kb)" -gt "$MAX_KB" ]; do
	oldest="$(find "$DEST" -type f -name '*.journal' -printf '%T@ %p\n' | sort -n | head -1 | cut -d' ' -f2-)"
	[ -n "$oldest" ] || break
	rm -f "$oldest"
done
find "$DEST" -mindepth 1 -type d -empty -delete 2>/dev/null

sync
log "saved $n journal file(s) to $target; saved logs now $(total_kb) KB (cap $MAX_KB KB)"
exit 0
