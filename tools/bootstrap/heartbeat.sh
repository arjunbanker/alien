#!/bin/sh
# Run a long, otherwise silent cold-bootstrap step and print a progress line to stderr
# every $ALIEN_HEARTBEAT_SECS seconds (default 30; 0 disables) until it exits.
# Usage: tools/bootstrap/heartbeat.sh LABEL COMMAND [ARGS...]
# The command's exit status is returned unchanged, and Ctrl-C stops it. POSIX sh only,
# because it runs before any Alien compiler exists.
set -u
label=$1
shift
secs=${ALIEN_HEARTBEAT_SECS:-30}
case $secs in '' | *[!0-9]*) secs=30 ;; esac
if [ "$secs" -eq 0 ]; then exec "$@"; fi

# A background job in a non-interactive shell ignores SIGINT, so forward signals by hand.
"$@" &
pid=$!
trap 'kill -TERM "$pid" 2>/dev/null' INT TERM HUP
start=$(date +%s)

(
	while sleep "$secs"; do
		kill -0 "$pid" 2>/dev/null || exit 0
		e=$(($(date +%s) - start))
		kb=$(ps -o rss= -p "$pid" 2>/dev/null | tr -d ' ')
		case $kb in '' | *[!0-9]*) kb=0 ;; esac
		printf '[%s] still running: %dm%02ds elapsed, %d MB resident\n' \
			"$label" $((e / 60)) $((e % 60)) $((kb / 1024)) >&2
	done
) &
hb=$!

rc=0
wait "$pid" || rc=$?
# A trapped signal interrupts wait early; keep waiting for the command's real exit status.
while kill -0 "$pid" 2>/dev/null; do
	rc=0
	wait "$pid" || rc=$?
done
kill "$hb" 2>/dev/null
wait "$hb" 2>/dev/null
exit "$rc"
