#!/bin/bash
# Inside the container: Xvfb :99 + openbox, then the probe. Args go to the probe (--m=..., etc.).
# Mounts: /electron (unpacked Electron, read-only), /app (research/a0-probes, read-only), /out (results).
set -u
export HOME=/tmp/home DISPLAY=:99
Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/out/xvfb.log 2>&1 &
for _ in $(seq 1 50); do xdpyinfo >/dev/null 2>&1 && break; sleep 0.1; done
eval "$(dbus-launch --sh-syntax)"
openbox >/out/openbox.log 2>&1 &
for _ in $(seq 1 50); do xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q 'window id' && break; sleep 0.1; done
xdotool mousemove 1590 990
/electron/electron --no-sandbox --ozone-platform=x11 /app --out=/out --screen=xvfb --build-info=/build-info.json "$@" >/out/electron.log 2>&1
echo "exit=$?" >> /out/electron.log
