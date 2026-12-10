# Docker, Linux & ROS Environment Subsystem Architecture

## 1. Subsystem Overview & Ownership Boundaries

This document defines the architecture, team boundaries, integration contracts, and implementation roadmap for the **Docker, Linux & ROS Environment** subsystem of the **Scalable ROS** Cloud Native Platform.

### Owned by This Subsystem
- `docker/ros-dev/Dockerfile` — Ubuntu 22.04 + ROS 2 Humble base image, non-root `ros` user, build tools, healthcheck, and PID 1 signal handling (`tini`).
- `docker/ros-dev/entrypoint.sh` — Workspace initialization (`/home/ros/ros2_ws/{src,build,install,log}`), ROS environment sourcing, and command execution.
- `docker/ros-dev/scripts/healthcheck.sh` — Container readiness/liveness probe for Docker and Kubernetes.
- `docker/ros-dev/scripts/verify-ros-env.sh` — In-container verification script (`ros2`, `colcon` smoke build, user/workspace checks).
- `docker/ros-dev/.dockerignore` — Scoped build context exclusions.
- `docker/ros-gui/Dockerfile` — Optional Milestone 2 layer (`FROM scalable-ros/ros2-dev:humble-m1`) adding Gazebo Fortress (`ros-humble-ros-gz`), RViz2 (`ros-humble-rviz2`), Mesa software OpenGL (`llvmpipe`), `Xvfb`, `fluxbox`, `x11vnc`, and `noVNC`/`websockify`.
- `docker/ros-gui/gui-entrypoint.sh` — Starts virtual display (`:1`), `fluxbox`, localhost-bound password-protected `x11vnc`, and `websockify` (`6080`) before chaining into `ros-entrypoint.sh`.
- `docker/ros-gui/scripts/gui-healthcheck.sh`, `docker/ros-gui/scripts/verify-ros-gui.sh`, & `docker/ros-gui/scripts/verify-ros-gz-bridge.sh` — GUI, Gazebo Fortress, RViz2, noVNC, and `ros_gz_bridge` + `rosdep`/`colcon` verification scripts.
- `docker/docker-compose.yml` & `docker/.env.example` — Local orchestration for `ros-workspace` (default) and `ros-gui` (`--profile gui`), with resource limits, `no-new-privileges:true`, localhost-only port binding, and shared `ros2_ws_data` volume.
- `docker/scripts/run-acceptance-tests.ps1` — Single repeatable host-side acceptance-test entry point orchestrating Compose, M1–M6 verification scripts, hardening, persistence, and Kustomize checks.
- `docs/architecture/docker-ros-subsystem.md`, `docs/architecture/backend-execution-contract.md`, & `docs/architecture/teammate-handoff-checklist.md` — Subsystem documentation, Backend/K8s contracts, handoff checklists, and ADRs.

### Explicitly Outside Ownership (Do Not Modify)
- **Frontend (`src/`, `public/`, `index.html`, `package.json`, `vite.config.js`):** Owned by UI/Frontend contributors.
- **Backend Control Plane:** Future API service managing container/pod lifecycle, auth, and WebSocket bridges.
- **Kubernetes / AWS EKS:** Future cluster manifests, Helm charts, Ingress, and EFS/EBS CSI storage classes.
- **Remote Desktop / Screen Sharing:** Future X11/Wayland + VNC/noVNC/WebRTC streaming layer (to be layered cleanly in a later milestone).

---

## 2. Cross-Team Dependency Matrix

| Partner Team | What This Subsystem Provides | What This Subsystem Needs Later |
|---|---|---|
| **Backend Control Plane** | Stable image tag (`scalable-ros/ros2-dev:humble-m1`), predictable workspace path (`/home/ros/ros2_ws`), OCI labels (`com.scalableros.*`), `tini` PID 1 handling, `HEALTHCHECK`, and `ROS_DOMAIN_ID` env contract. | Container lifecycle API (create/start/stop/exec), per-user volume mount injection, and WebSocket PTY/file-API proxy. |
| **Kubernetes / EKS** | Non-root user (`ros`, UID/GID `1000`), no privileged mode required for Milestone 1, `exec`-based healthcheck script (`/usr/local/bin/ros-healthcheck.sh`), and single mount point (`/home/ros/ros2_ws`). | Pod security context (`fsGroup: 1000`), PVC/EFS volume provisioning, and resource quota enforcement. |
| **Frontend UI** | Workspace directory layout (`ros2_ws/{src,build,install,log}`) matching `src/components/FileExplorer.jsx`, and standard bash ROS prompt environment matching `src/components/Terminal.jsx`. | Backend API integration for File Explorer, Code Editor, and Terminal panels (out of scope for Milestone 1). |
| **Remote Desktop** | Clean Ubuntu 22.04 + ROS 2 Humble base image that can be extended with `ros-humble-desktop`, Gazebo, Xvfb, and noVNC/WebRTC in Milestone 2/3. | Display/GPU requirements (`DISPLAY`, VNC port `5900` / noVNC `6080`, or WebRTC signaling). |

---

## 3. Implementation Roadmap

### Milestone 1 — Base Linux + ROS 2 Container (Current)
- Ubuntu 22.04 + ROS 2 Humble (`ros:humble-ros-base-jammy`) base image.
- Non-root `ros` user (UID/GID `1000`), `tini`, `colcon`, `rosdep`, `vcstool`, `git`, `cmake`, `build-essential`.
- Standard `/home/ros/ros2_ws/{src,build,install,log}` workspace + persistent Compose volume.
- Healthcheck (`/usr/local/bin/ros-healthcheck.sh`) and verification script (`/usr/local/bin/verify-ros-env.sh`).
- **Immediate readiness:** Zero dependencies on other teams.

### Milestone 2 — GUI, Gazebo & Remote Desktop Layer (Implemented via `--profile gui`)
- Layered `docker/ros-gui/Dockerfile` extending `scalable-ros/ros2-dev:humble-m1` with `ros-humble-ros-gz` (Gazebo Fortress 6.18), `ros-humble-rviz2`, Mesa software OpenGL (`LIBGL_ALWAYS_SOFTWARE=1`), `Xvfb`, `fluxbox`, `x11vnc` (bound to `127.0.0.1:5900` with `-rfbauth`), and `noVNC`/`websockify` bound only to `127.0.0.1:6080`.
- Resource defaults on `ros-gui`: `shm_size: 1gb`, `mem_limit: 4g`, `cpus: 4.0`, `pids_limit: 512`, `no-new-privileges:true`.
- Coordinate production TLS/auth proxy and optional GPU passthrough with the Backend and Remote Desktop teams in later milestones.

### Milestone 3 — Backend Control Plane Integration Contract (Documented & Isolation Verified)
- Documented the proposed multi-tenant `ROS_DOMAIN_ID` isolation model (`0–101` safe portable range), API-neutral Backend execution contract (`argv` array, `cwd` confinement, env allowlist, streaming/timeouts), and Kubernetes handoff requirements in [backend-execution-contract.md](backend-execution-contract.md).
- Verified same-domain discovery (`41 -> 41`, `43 -> 43`), cross-domain topic isolation (`41 -> 42`, `43 -> 44`), and `ROS_DOMAIN_ID` propagation through `ros_gz_bridge parameter_bridge` using disposable hardened containers.

### Milestone 4 — Security Hardening & Resource Limits (Implemented)
- Enforced `read_only: true`, `cap_drop: [ALL]`, `security_opt: [no-new-privileges:true]`, and explicit `mem_limit` / `cpus` / `pids_limit` on both `ros-workspace` and `ros-gui` in `docker/docker-compose.yml`.
- Configured scoped `tmpfs` mounts with `uid=1000,gid=1000` for runtime-writable paths (`/tmp` with `nosuid,nodev,exec`; `/home/ros/{.ros,.cache,.ignition,.sdformat,.fluxbox,.vnc,.config}` with `nosuid,nodev,noexec`), matching Kubernetes `readOnlyRootFilesystem: true` + `emptyDir` patterns.
- Image CVE scanning via `docker scout` requires `docker login` on the host before running `docker scout cves`.

### Milestone 5 — Kubernetes / EKS Readiness (Compatibility Validated)
- Produced validation-only compatibility manifests under `docs/architecture/k8s-validation/` (`kustomization.yaml`, `ros-workspace-pod.yaml`, `ros-gui-pod.yaml`).
- Mapped `read_only`, `cap_drop: [ALL]`, `no-new-privileges`, `1000:1000` user/group, `fsGroup: 1000`, `/dev/shm` `Memory`-backed `emptyDir`, `emptyDir` ephemeral mounts, `secretKeyRef` for `VNC_PASSWORD`, and `startupProbe`/`readinessProbe`/`livenessProbe`.

### Milestone 7 — Integration Readiness & Reproducible Acceptance Tests (Implemented)
- Added [run-acceptance-tests.ps1](../../docker/scripts/run-acceptance-tests.ps1) as the single repeatable acceptance-test entry point reusing existing in-container verification scripts (`verify-ros-env.sh`, `verify-ros-gui.sh`, `verify-ros-gz-bridge.sh`).
- Documented partner sign-off items in [teammate-handoff-checklist.md](teammate-handoff-checklist.md).

---

## 4. Architectural Decision Records (ADRs)

### ADR-001: ROS 2 Humble (`ros:humble-ros-base-jammy`) as Milestone 1 Base Image
- **Decision:** Use official `ros:humble-ros-base-jammy` (Ubuntu 22.04 LTS + ROS 2 Humble LTS).
- **Rationale:** Humble is an LTS release with mature ecosystem support for Gazebo and ROS 2 packages; `ros-base` keeps Milestone 1 image size small and fast to build while remaining directly extensible to `desktop` + GUI tools in Milestone 2.
- **Consequences:** Subsequent GUI/Gazebo milestones can layer on top without changing the core workspace contract.

### ADR-002: Scoped `docker/` Directory & Build Context
- **Decision:** Place all Dockerfiles, scripts, and Compose files under `docker/` with `build.context: ./ros-dev` rather than at the repository root.
- **Rationale:** Prevents build-context bloat from `node_modules/` and avoids touching or conflicting with Frontend team files (`package.json`, `src/`, `vite.config.js`).
- **Consequences:** `docker compose -f docker/docker-compose.yml` operates independently of the Vite frontend build.

### ADR-003: Non-Root `ros` User (UID/GID `1000`) + `tini` Entrypoint
- **Decision:** Run the container as non-root user `ros` (`1000:1000`) with `/usr/bin/tini` as PID 1 and `CMD ["sleep", "infinity"]`.
- **Rationale:** Matches Kubernetes `runAsNonRoot` best practices, avoids root-owned files on mounted workspace volumes, and ensures clean signal handling (`SIGTERM`/`SIGINT`) when the Backend Control Plane stops or restarts workspace containers.

### ADR-004: Workspace Root `/home/ros/ros2_ws`
- **Decision:** Standardize on `/home/ros/ros2_ws` containing `src/`, `build/`, `install/`, and `log/`.
- **Rationale:** Directly matches the `ros2_ws` structure modeled in `src/components/FileExplorer.jsx`, ensuring seamless alignment when the Backend connects the UI to live containers.

### ADR-005: Layered Optional `ros-gui` Profile with Gazebo Fortress & Localhost noVNC
- **Decision:** Keep `scalable-ros/ros2-dev:humble-m1` (`ros-workspace`) headless and minimal, and layer Gazebo Fortress (`ros-humble-ros-gz`), `ros-humble-rviz2`, `Xvfb`, `fluxbox`, `x11vnc`, and `noVNC`/`websockify` in a separate Compose profile (`--profile gui`). Bind noVNC only to `127.0.0.1:6080` with `x11vnc -rfbauth` and `LIBGL_ALWAYS_SOFTWARE=1`.
- **Rationale:** Avoids bloating headless workspaces, prevents public port exposure, and works reliably on Windows/WSL2/Docker Desktop without requiring host GPU passthrough.

---

## 5. Runbook: Windows PowerShell & In-Container Linux Commands

### Windows PowerShell (Host)
```powershell
# 1. Start headless ROS 2 workspace (Milestone 1)
docker compose -f .\docker\docker-compose.yml up -d

# 2. Run Milestone 1 verification
docker exec scalable-ros-ws /usr/local/bin/verify-ros-env.sh

# 3. Build and start optional GUI + Gazebo + RViz2 workspace (Milestone 2)
docker compose -f .\docker\docker-compose.yml --profile gui up -d --build ros-gui

# 4. Run Milestone 2 verification (Gazebo, RViz2, Xvfb, Mesa, noVNC)
docker exec scalable-ros-gui /usr/local/bin/verify-ros-gui.sh

# 5. Run M3-A End-to-End ROS 2 + Gazebo Fortress bridge & temp workspace build test
docker exec scalable-ros-gui /usr/local/bin/verify-ros-gz-bridge.sh

# 5. Open an interactive ROS 2 shell
docker exec -it scalable-ros-ws bash

# 6. Access noVNC in browser (localhost only, password from docker/.env or VNC_PASSWORD)
# http://127.0.0.1:6080/vnc.html
```

### Inside Container (Linux `ros` User)
```bash
# Verify ROS 2 and workspace
echo "$ROS_DISTRO" && id
ls -la /home/ros/ros2_ws

# Build ROS 2 packages in workspace
cd /home/ros/ros2_ws
colcon build --symlink-install
source install/setup.bash

# Run Gazebo Fortress headless or GUI (on DISPLAY=:1 in ros-gui)
ign gazebo -s -r --iterations 5 empty.sdf
ign gazebo empty.sdf

# Launch RViz2 (in ros-gui on DISPLAY=:1)
rviz2
```

---

## 6. Troubleshooting Common Failures
- **`failed to connect to the docker API at npipe:////./pipe/dockerDesktopLinuxEngine`:** Docker Desktop is not running. Start Docker Desktop on Windows and wait for the Linux engine to report ready (`docker info`).
- **CRLF line-ending errors (`env: 'bash\r': No such file or directory`):** Both Dockerfiles strip `\r` via `sed -i 's/\r$//'`; if mounting or copying new scripts from Windows, save them with LF line endings.
- **Qt / RViz2 crashes or black screen in container:** Ensure `shm_size: "1gb"`, `QT_X11_NO_MITSHM=1`, and `LIBGL_ALWAYS_SOFTWARE=1` are set (already configured on `ros-gui`).
- **noVNC connection refused on `127.0.0.1:6080`:** Check `docker ps` for `scalable-ros-gui` health and inspect `/tmp/xvfb.log`, `/tmp/x11vnc.log`, and `/tmp/novnc.log` inside the container.
- **Bridge test (`verify-ros-gz-bridge.sh`):**
  - **Prerequisites:** Running `scalable-ros-gui` container with `ros_gz_bridge` (`parameter_bridge`), `ign`, `ros2`, `colcon`, and `rosdep`.
  - **Expected output:** Gazebo `/clock` (`ignition.msgs.Clock`) discovered, `ros2 topic echo /clock --once` prints `sec:`/`nanosec:`, `rosdep check` + `colcon build` pass on the temporary `my_bridge_smoke` package, and `ros2 run my_bridge_smoke clock_check` exits `0`.
  - **Timeouts & cleanup:** Topic discovery polls are bounded to 15s, `ros2 topic echo` / `ros2 run` use `timeout`, and an `EXIT` trap terminates `ign gazebo` and `parameter_bridge` and removes the temporary workspace without touching `/home/ros/ros2_ws`.
  - **Diagnosing failures:** Inspect `/tmp/gz_sim_test.log` and `/tmp/gz_bridge_test.log` inside `scalable-ros-gui`, or run `rosdep update --rosdistro humble` if the `ros` user cache is missing.

---

## 7. Kubernetes Security & Persistent-Storage Compatibility (Milestone 5)

### Docker Compose to Kubernetes Mapping
| Docker Compose Setting | Kubernetes Equivalent | Semantic Difference / Justification |
|---|---|---|
| `read_only: true` | `container.securityContext.readOnlyRootFilesystem: true` | Identical rootfs immutability; all runtime writes must land on mounted volumes or `emptyDir`. |
| `USER ros` (UID/GID `1000`) | `runAsNonRoot: true`, `runAsUser: 1000`, `runAsGroup: 1000`, `fsGroup: 1000` | Docker pre-populates empty named volumes with image `1000:1000` ownership; Kubernetes PVCs start empty and root-owned on EBS/XFS, requiring `fsGroup: 1000` (`OnRootMismatch`). |
| `cap_drop: [ALL]` | `capabilities.drop: ["ALL"]` | Equivalent; neither `ros-workspace` nor `ros-gui` requires Linux capabilities. |
| `no-new-privileges:true` | `allowPrivilegeEscalation: false` | Equivalent; blocks `sudo`/setuid elevation at runtime. |
| `mem_limit: 2g` / `cpus: 2.0` (`ros-workspace`) | `requests: 500m/512Mi`, `limits: 2/2Gi` | Kubernetes separates scheduler `requests` from cgroup `limits`. |
| `mem_limit: 4g`, `shm_size: 1gb` (`ros-gui`) | `requests: 1/2Gi`, `limits: 4/5Gi` + `/dev/shm` `emptyDir` (`medium: Memory`, `sizeLimit: 1Gi`) | K8s defaults `/dev/shm` to `64Mi` and has no `shmSize` field; `Memory`-backed `emptyDir` counts against the `5Gi` memory limit (`4Gi` app + `1Gi` shm). |
| `pids_limit: 256` / `512` | Kubelet `PodPidsLimit` (node-level) | No standard Pod-spec field in K8s; enforce via node kubelet config. |
| `tmpfs` mounts (`/tmp`, `/home/ros/.*`) | `emptyDir` volumes with `sizeLimit` | Docker `tmpfs` defaults to `noexec` (requiring explicit `exec` on `/tmp`); K8s `emptyDir` allows `exec` by default. `/home/ros/.vnc` uses `medium: Memory` so VNC auth data stays in RAM. |
| `ros2_ws_data:/home/ros/ros2_ws` | `PersistentVolumeClaim` (`ReadWriteOnce` EBS `gp3` or RWX EFS) | `ros-entrypoint.sh` creates `src/`, `build/`, `install/`, `log/` on mount. |
| `127.0.0.1:6080:6080` + `VNC_PASSWORD` | `ClusterIP` `Service` (`6080`) + `secretKeyRef` | Never expose noVNC publicly; route through Backend/Ingress auth + TLS proxy. |
| `HEALTHCHECK` (`ros-healthcheck.sh` / `ros-gui-healthcheck.sh`) | `startupProbe`, `readinessProbe`, `livenessProbe` | Measured probe runtimes are ~`0.36s` (`ros-workspace`) and ~`0.84s` (`ros-gui`), fitting `timeoutSeconds: 5` / `10` and `startupProbe` `failureThreshold: 6`. |

### Persistence vs Ephemeral Classification
- **Persistent (`/home/ros/ros2_ws` PVC):** `src/`, `build/`, `install/`, `log/` — user source code and `colcon` artifacts must survive Pod rescheduling.
- **Ephemeral (`emptyDir`):** `/tmp`, `/dev/shm`, `/home/ros/.ros` (ROS logs & `rosdep` cache), `/home/ros/.ignition`, `/home/ros/.sdformat`, `/home/ros/.fluxbox`, `/home/ros/.vnc` (`Memory`), `/home/ros/.config`, `/home/ros/.cache`.

### Handoff Needed From Kubernetes & Backend Teams
1. **Kubernetes / EKS team:** Provision StorageClass (`ebs-gp3` or EFS Access Point enforcing UID/GID `1000`), `PodPidsLimit` node policy, `ros-gui-vnc-secret` Secret lifecycle, and Ingress/NetworkPolicy restricting port `6080` to the authenticated proxy.
2. **Backend Control Plane team:** Inject per-workspace PVC claim names, `ROS_DOMAIN_ID`, and `VNC_PASSWORD` Secret references when creating workspace Pods.
