#!/usr/bin/env bash
set -euo pipefail

DISPLAY_NUM="${DISPLAY:-:1}"
DISPLAY_INDEX="${DISPLAY_NUM#:}"
SCREEN_RES="${VNC_RESOLUTION:-1920x1080x24}"
NOVNC_PORT="${NOVNC_PORT:-6080}"
VNC_INTERNAL_PORT="${VNC_INTERNAL_PORT:-5900}"
VNC_PASSWORD="${VNC_PASSWORD:-scalableros}"

mkdir -p /home/ros/.vnc

# Store VNC password in ~/.vnc/passwd so it is never passed on the process CLI.
x11vnc -storepasswd "${VNC_PASSWORD}" /home/ros/.vnc/passwd >/dev/null 2>&1
chmod 600 /home/ros/.vnc/passwd

# Clean stale Xvfb lock/socket files left behind after an ungraceful container restart.
rm -f "/tmp/.X${DISPLAY_INDEX}-lock" "/tmp/.X11-unix/X${DISPLAY_INDEX}"

# Start virtual X11 framebuffer
Xvfb "${DISPLAY_NUM}" -screen 0 "${SCREEN_RES}" -ac +extension GLX +render -noreset >/tmp/xvfb.log 2>&1 &
XVFB_PID=$!

# Wait briefly for X11 socket readiness
for _ in $(seq 1 20); do
  if xdpyinfo -display "${DISPLAY_NUM}" >/dev/null 2>&1; then
    break
  fi
  sleep 0.25
done

# Start lightweight window manager
DISPLAY="${DISPLAY_NUM}" fluxbox >/tmp/fluxbox.log 2>&1 &
FLUXBOX_PID=$!

# Start VNC server bound only to localhost inside the container
x11vnc \
  -display "${DISPLAY_NUM}" \
  -rfbport "${VNC_INTERNAL_PORT}" \
  -rfbauth /home/ros/.vnc/passwd \
  -listen 127.0.0.1 \
  -forever \
  -shared \
  -noxdamage \
  >/tmp/x11vnc.log 2>&1 &
X11VNC_PID=$!

# Start noVNC / websockify proxy for browser-based access
websockify --web=/usr/share/novnc/ "${NOVNC_PORT}" "127.0.0.1:${VNC_INTERNAL_PORT}" >/tmp/novnc.log 2>&1 &
NOVNC_PID=$!

cleanup() {
  kill "${NOVNC_PID}" "${X11VNC_PID}" "${FLUXBOX_PID}" "${XVFB_PID}" >/dev/null 2>&1 || true
  rm -f "/tmp/.X${DISPLAY_INDEX}-lock" "/tmp/.X11-unix/X${DISPLAY_INDEX}"
}
trap cleanup EXIT

exec /usr/local/bin/ros-entrypoint.sh "$@"
