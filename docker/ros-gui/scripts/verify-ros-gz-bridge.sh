#!/usr/bin/env bash
set -euo pipefail

ROS_DISTRO="${ROS_DISTRO:-humble}"
GZ_PID=""
BRIDGE_PID=""
TMP_WS=""

cleanup() {
  set +e
  if [ -n "${BRIDGE_PID}" ]; then
    pkill -TERM -P "${BRIDGE_PID}" >/dev/null 2>&1 || true
    kill "${BRIDGE_PID}" >/dev/null 2>&1 || true
    wait "${BRIDGE_PID}" >/dev/null 2>&1 || true
  fi
  if [ -n "${GZ_PID}" ]; then
    pkill -TERM -P "${GZ_PID}" >/dev/null 2>&1 || true
    kill "${GZ_PID}" >/dev/null 2>&1 || true
    wait "${GZ_PID}" >/dev/null 2>&1 || true
  fi
  if [ -n "${TMP_WS}" ] && [ -d "${TMP_WS}" ]; then
    rm -rf "${TMP_WS}"
  fi
}
trap cleanup EXIT

set +u
# shellcheck disable=SC1090
source "/opt/ros/${ROS_DISTRO}/setup.bash"
set -u

echo "=== 1. Prerequisites ==="
echo "User: $(id -un) (uid=$(id -u), gid=$(id -g))"
echo "ROS_DISTRO: ${ROS_DISTRO}"
command -v ros2
command -v colcon
command -v ign
command -v rosdep
ign gazebo --version
ros2 pkg executables ros_gz_bridge | grep -E "parameter_bridge"

echo "=== 2. Gazebo Fortress + ros_gz_bridge Live Test ==="
ign gazebo -s -r -v 1 empty.sdf >/tmp/gz_sim_test.log 2>&1 &
GZ_PID=$!

FOUND_GZ_CLOCK=0
for _ in $(seq 1 30); do
  if ign topic -l 2>/dev/null | grep -qx "/clock"; then
    FOUND_GZ_CLOCK=1
    break
  fi
  sleep 0.5
done

if [ "${FOUND_GZ_CLOCK}" -ne 1 ]; then
  echo "ERROR: Gazebo /clock topic did not appear within 15s"
  cat /tmp/gz_sim_test.log || true
  exit 1
fi

echo "Discovered Gazebo topic info for /clock:"
ign topic -i -t /clock

echo "Starting parameter_bridge: /clock@rosgraph_msgs/msg/Clock[ignition.msgs.Clock"
ros2 run ros_gz_bridge parameter_bridge /clock@rosgraph_msgs/msg/Clock[ignition.msgs.Clock >/tmp/gz_bridge_test.log 2>&1 &
BRIDGE_PID=$!

FOUND_ROS_CLOCK=0
for _ in $(seq 1 30); do
  if ros2 topic list 2>/dev/null | grep -qx "/clock"; then
    FOUND_ROS_CLOCK=1
    break
  fi
  sleep 0.5
done

if [ "${FOUND_ROS_CLOCK}" -ne 1 ]; then
  echo "ERROR: Bridged /clock topic did not appear in ROS 2 within 15s"
  cat /tmp/gz_bridge_test.log || true
  exit 1
fi

echo "Waiting for message on ROS 2 /clock..."
CLOCK_MSG="$(timeout 15s ros2 topic echo /clock --once)"
echo "${CLOCK_MSG}"
echo "${CLOCK_MSG}" | grep -q "sec:"
echo "Bridge message delivery verified: PASS"

# Stop Gazebo and bridge before workspace build test
pkill -TERM -P "${BRIDGE_PID}" >/dev/null 2>&1 || true
pkill -TERM -P "${GZ_PID}" >/dev/null 2>&1 || true
kill "${BRIDGE_PID}" "${GZ_PID}" >/dev/null 2>&1 || true
wait "${BRIDGE_PID}" "${GZ_PID}" >/dev/null 2>&1 || true
BRIDGE_PID=""
GZ_PID=""

echo "=== 3. Temporary Workspace rosdep & colcon Build Test ==="
TMP_WS="$(mktemp -d)"
PKG_DIR="${TMP_WS}/src/my_bridge_smoke"
mkdir -p "${PKG_DIR}/my_bridge_smoke" "${PKG_DIR}/resource"

touch "${PKG_DIR}/resource/my_bridge_smoke"
cat > "${PKG_DIR}/package.xml" <<'EOF'
<?xml version="1.0"?>
<package format="3">
  <name>my_bridge_smoke</name>
  <version>0.0.1</version>
  <description>Temporary smoke test package for ROS 2 + ros_gz_bridge environment</description>
  <maintainer email="ros@example.com">ros</maintainer>
  <license>Apache-2.0</license>
  <depend>rclpy</depend>
  <depend>rosgraph_msgs</depend>
  <export>
    <build_type>ament_python</build_type>
  </export>
</package>
EOF

cat > "${PKG_DIR}/setup.cfg" <<'EOF'
[develop]
script_dir=$base/lib/my_bridge_smoke
[install]
install_scripts=$base/lib/my_bridge_smoke
EOF

cat > "${PKG_DIR}/setup.py" <<'EOF'
from setuptools import find_packages, setup

package_name = 'my_bridge_smoke'

setup(
    name=package_name,
    version='0.0.1',
    packages=find_packages(exclude=['test']),
    data_files=[
        ('share/ament_index/resource_index/packages', ['resource/' + package_name]),
        ('share/' + package_name, ['package.xml']),
    ],
    install_requires=['setuptools'],
    zip_safe=True,
    maintainer='ros',
    maintainer_email='ros@example.com',
    description='Temporary smoke test package',
    license='Apache-2.0',
    entry_points={
        'console_scripts': [
            'clock_check = my_bridge_smoke.clock_check:main',
        ],
    },
)
EOF

touch "${PKG_DIR}/my_bridge_smoke/__init__.py"
cat > "${PKG_DIR}/my_bridge_smoke/clock_check.py" <<'EOF'
import rclpy
from rclpy.node import Node
from rosgraph_msgs.msg import Clock


class ClockCheckNode(Node):
    def __init__(self):
        super().__init__('clock_check_smoke')
        self.msg_type = Clock


def main():
    rclpy.init()
    node = ClockCheckNode()
    node.get_logger().info('my_bridge_smoke node initialized with rosgraph_msgs.msg.Clock')
    node.destroy_node()
    rclpy.shutdown()


if __name__ == '__main__':
    main()
EOF

(
  cd "${TMP_WS}"
  if [ ! -d "${HOME}/.ros/rosdep/sources.cache" ]; then
    rosdep update --rosdistro "${ROS_DISTRO}"
  fi
  rosdep check --from-paths src --ignore-src
  colcon build --base-paths src --event-handlers console_direct+
  set +u
  # shellcheck disable=SC1091
  source "${TMP_WS}/install/setup.bash"
  set -u
  NODE_OUT="$(timeout 10s ros2 run my_bridge_smoke clock_check 2>&1)"
  echo "${NODE_OUT}"
  echo "${NODE_OUT}" | grep -q "my_bridge_smoke node initialized"
)

echo "=== M3-A Bridge & Workspace Verification: PASS ==="
