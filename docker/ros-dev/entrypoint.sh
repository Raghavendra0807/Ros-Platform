#!/usr/bin/env bash
set -euo pipefail

ROS_DISTRO="${ROS_DISTRO:-humble}"
WORKSPACE_DIR="${ROS_WORKSPACE_DIR:-/home/ros/ros2_ws}"

# Ensure standard colcon workspace directories exist even when a fresh volume is mounted.
mkdir -p \
  "${WORKSPACE_DIR}/src" \
  "${WORKSPACE_DIR}/build" \
  "${WORKSPACE_DIR}/install" \
  "${WORKSPACE_DIR}/log"

# Source base ROS 2 environment (temporarily relax -u for ROS setup scripts).
set +u
if [ -f "/opt/ros/${ROS_DISTRO}/setup.bash" ]; then
  # shellcheck disable=SC1090
  source "/opt/ros/${ROS_DISTRO}/setup.bash"
fi

if [ -f "${WORKSPACE_DIR}/install/setup.bash" ]; then
  # shellcheck disable=SC1090
  source "${WORKSPACE_DIR}/install/setup.bash"
fi
set -u

exec "$@"
