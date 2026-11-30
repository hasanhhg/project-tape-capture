#!/bin/sh
# Starts the unattended tape recorder in the background and restarts it if it ever crashes.
# It stays stopped after "python3 tapecap.py stop" or a full disk (those exit with code 0).
# Messages go to run.log in the tapes folder (default ~/tapes, change it with TAPECAP_DIR).
cd "$(dirname "$0")" || exit 1
mkdir -p "${TAPECAP_DIR:-$HOME/tapes}"
if pgrep -f "^python3 tapecap.py run" >/dev/null; then
    echo "recorder already running"
    exit 0
fi
nohup setsid sh -c 'until python3 tapecap.py run; do echo "$(date +%T)  recorder crashed, restarting in 5 s"; sleep 5; done' \
    >> "${TAPECAP_DIR:-$HOME/tapes}/run.log" 2>&1 </dev/null &
sleep 2
if pgrep -f "^python3 tapecap.py run" >/dev/null; then
    echo "recorder started. Press play on the camera."
else
    echo "recorder did NOT start, see ${TAPECAP_DIR:-$HOME/tapes}/run.log"
fi
