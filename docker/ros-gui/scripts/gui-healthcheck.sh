#!/usr/bin/env bash
set -euo pipefail

/usr/local/bin/ros-healthcheck.sh

ROS_DISTRO="${ROS_DISTRO:-humble}"
DISPLAY_NUM="${DISPLAY:-:1}"
NOVNC_PORT="${NOVNC_PORT:-6080}"

set +u
# shellcheck disable=SC1090
source "/opt/ros/${ROS_DISTRO}/setup.bash"
set -u

xdpyinfo -display "${DISPLAY_NUM}" >/dev/null 2>&1
command -v ign >/dev/null 2>&1
command -v rviz2 >/dev/null 2>&1
pgrep -f "websockify.*${NOVNC_PORT}" >/dev/null 2>&1
