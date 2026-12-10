# syntax=docker/dockerfile:1.7
ARG BASE_IMAGE=scalable-ros/ros2-dev:humble-m1
FROM ${BASE_IMAGE}

USER root

ENV DEBIAN_FRONTEND=noninteractive \
    DISPLAY=:1 \
    VNC_RESOLUTION=1920x1080x24 \
    NOVNC_PORT=6080 \
    VNC_INTERNAL_PORT=5900 \
    LIBGL_ALWAYS_SOFTWARE=1 \
    QT_X11_NO_MITSHM=1

LABEL org.opencontainers.image.title="Scalable ROS 2 GUI & Simulation Environment" \
      org.opencontainers.image.description="Optional Gazebo Fortress, RViz2, and localhost noVNC layer for Scalable ROS" \
      com.scalableros.subsystem="docker-linux-ros" \
      com.scalableros.milestone="2" \
      com.scalableros.gui.protocol="novnc"

RUN apt-get update && apt-get install -y -o Acquire::Retries=5 --no-install-recommends \
        fluxbox \
        libgl1-mesa-dri \
        mesa-utils \
        novnc \
        procps \
        websockify \
        x11-utils \
        x11vnc \
        xvfb \
    && apt-get install -y -o Acquire::Retries=5 --no-install-recommends \
        ros-humble-ros-gz \
        ros-humble-rviz2 \
    && rm -rf /var/lib/apt/lists/*

COPY --chmod=0755 gui-entrypoint.sh /usr/local/bin/ros-gui-entrypoint.sh
COPY --chmod=0755 scripts/gui-healthcheck.sh /usr/local/bin/ros-gui-healthcheck.sh
COPY --chmod=0755 scripts/verify-ros-gui.sh /usr/local/bin/verify-ros-gui.sh
COPY --chmod=0755 scripts/verify-ros-gz-bridge.sh /usr/local/bin/verify-ros-gz-bridge.sh

RUN sed -i 's/\r$//' \
    /usr/local/bin/ros-gui-entrypoint.sh \
    /usr/local/bin/ros-gui-healthcheck.sh \
    /usr/local/bin/verify-ros-gui.sh \
    /usr/local/bin/verify-ros-gz-bridge.sh

USER ros
WORKDIR /home/ros/ros2_ws

EXPOSE 6080

HEALTHCHECK --interval=30s --timeout=10s --start-period=20s --retries=3 \
    CMD ["/usr/local/bin/ros-gui-healthcheck.sh"]

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/ros-gui-entrypoint.sh"]
CMD ["sleep", "infinity"]
