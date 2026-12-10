#!/usr/bin/env bash
set -euo pipefail

ROS_DISTRO="${ROS_DISTRO:-humble}"
WORKSPACE_DIR="${ROS_WORKSPACE_DIR:-/home/ros/ros2_ws}"

test -f "/opt/ros/${ROS_DISTRO}/setup.bash"
test -d "${WORKSPACE_DIR}/src"

set +u
# shellcheck disable=SC1090
source "/opt/ros/${ROS_DISTRO}/setup.bash"
set -u

command -v ros2 >/dev/null 2>&1
command -v colcon >/dev/null 2>&1
