#!/usr/bin/env bash
set -euo pipefail

ROS_DISTRO="${ROS_DISTRO:-humble}"
WORKSPACE_DIR="${ROS_WORKSPACE_DIR:-/home/ros/ros2_ws}"

echo "=== ROS 2 Environment Verification ==="
echo "User: $(id -un) (uid=$(id -u), gid=$(id -g))"
echo "ROS_DISTRO: ${ROS_DISTRO}"
echo "Workspace: ${WORKSPACE_DIR}"

test "$(id -un)" = "ros"
test -d "${WORKSPACE_DIR}/src"

set +u
# shellcheck disable=SC1090
source "/opt/ros/${ROS_DISTRO}/setup.bash"
set -u

echo "ros2 CLI: $(command -v ros2)"
echo "colcon CLI: $(command -v colcon)"
ros2 --help >/dev/null

# Smoke-test colcon build in an isolated temporary workspace so user files stay clean.
TMP_WS="$(mktemp -d)"
trap 'rm -rf "${TMP_WS}"' EXIT
mkdir -p "${TMP_WS}/src"
(
  cd "${TMP_WS}"
  colcon build --base-paths src >/dev/null
)

echo "colcon smoke build: PASS"
echo "=== Verification Complete ==="
