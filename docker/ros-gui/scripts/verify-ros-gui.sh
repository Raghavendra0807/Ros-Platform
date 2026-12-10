#!/usr/bin/env bash
set -euo pipefail

echo "=== ROS 2 GUI & Gazebo Verification ==="
/usr/local/bin/verify-ros-env.sh

set +u
# shellcheck disable=SC1090
source "/opt/ros/${ROS_DISTRO:-humble}/setup.bash"
set -u

echo "Display: ${DISPLAY:-:1}"
xdpyinfo -display "${DISPLAY:-:1}" | sed -n '1,5p'

echo "--- OpenGL / Mesa Check ---"
LIBGL_ALWAYS_SOFTWARE="${LIBGL_ALWAYS_SOFTWARE:-1}" glxinfo -B | grep -E "OpenGL vendor|OpenGL renderer|OpenGL version" || true

echo "--- Gazebo Fortress Check ---"
ign gazebo --version
timeout 20s ign gazebo -s -r --iterations 5 -v 1 empty.sdf
echo "Gazebo headless simulation (5 iterations): PASS"

echo "--- RViz2 Check ---"
rviz2 --help >/dev/null
echo "rviz2 CLI check: PASS"

echo "--- noVNC / VNC Listener Check ---"
pgrep -af "x11vnc"
pgrep -af "websockify"
echo "=== GUI & Gazebo Verification Complete ==="
