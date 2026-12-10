# syntax=docker/dockerfile:1.7
FROM ros:humble-ros-base-jammy

ARG ROS_DISTRO=humble
ARG USERNAME=ros
ARG USER_UID=1000
ARG USER_GID=1000

ENV DEBIAN_FRONTEND=noninteractive \
    ROS_DISTRO=${ROS_DISTRO} \
    ROS_WORKSPACE_DIR=/home/${USERNAME}/ros2_ws \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

LABEL org.opencontainers.image.title="Scalable ROS 2 Development Environment" \
      org.opencontainers.image.description="Base Linux + ROS 2 Humble workspace container for the Scalable ROS platform" \
      com.scalableros.subsystem="docker-linux-ros" \
      com.scalableros.milestone="1" \
      com.scalableros.ros.distro="${ROS_DISTRO}" \
      com.scalableros.workspace.root="/home/${USERNAME}/ros2_ws"

# Install core Linux, build, and ROS 2 development utilities
RUN apt-get update && apt-get install -y --no-install-recommends \
        bash-completion \
        build-essential \
        ca-certificates \
        cmake \
        curl \
        git \
        python3-colcon-common-extensions \
        python3-pip \
        python3-rosdep \
        python3-vcstool \
        sudo \
        tini \
    && rm -rf /var/lib/apt/lists/*

# Initialize rosdep if not already initialized
RUN if [ ! -f /etc/ros/rosdep/sources.list.d/20-default.list ]; then \
      rosdep init; \
    fi

# Create non-root developer user (UID/GID 1000) for container & Kubernetes security
RUN groupadd --gid "${USER_GID}" "${USERNAME}" \
    && useradd --uid "${USER_UID}" --gid "${USER_GID}" -m -s /bin/bash "${USERNAME}" \
    && echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/${USERNAME}" \
    && chmod 0440 "/etc/sudoers.d/${USERNAME}"

# Prepare standard ROS 2 workspace layout matching the frontend FileExplorer
RUN mkdir -p \
        "/home/${USERNAME}/ros2_ws/src" \
        "/home/${USERNAME}/ros2_ws/build" \
        "/home/${USERNAME}/ros2_ws/install" \
        "/home/${USERNAME}/ros2_ws/log" \
    && chown -R "${USER_UID}:${USER_GID}" "/home/${USERNAME}"

# Auto-source ROS 2 and workspace overlay for interactive shells
RUN printf '\n# Scalable ROS environment\nif [ -f "/opt/ros/%s/setup.bash" ]; then\n  source "/opt/ros/%s/setup.bash"\nfi\nif [ -f "/home/%s/ros2_ws/install/setup.bash" ]; then\n  source "/home/%s/ros2_ws/install/setup.bash"\nfi\n' \
    "${ROS_DISTRO}" "${ROS_DISTRO}" "${USERNAME}" "${USERNAME}" >> "/home/${USERNAME}/.bashrc"

COPY --chmod=0755 entrypoint.sh /usr/local/bin/ros-entrypoint.sh
COPY --chmod=0755 scripts/healthcheck.sh /usr/local/bin/ros-healthcheck.sh
COPY --chmod=0755 scripts/verify-ros-env.sh /usr/local/bin/verify-ros-env.sh

# Normalize line endings in case scripts were checked out on Windows with CRLF
RUN sed -i 's/\r$//' \
    /usr/local/bin/ros-entrypoint.sh \
    /usr/local/bin/ros-healthcheck.sh \
    /usr/local/bin/verify-ros-env.sh

USER ${USERNAME}
WORKDIR /home/${USERNAME}/ros2_ws

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD ["/usr/local/bin/ros-healthcheck.sh"]

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/ros-entrypoint.sh"]
CMD ["sleep", "infinity"]
