# Teammate Handoff Checklist — Docker, Linux & ROS Environment

This checklist summarizes the integration contracts and verification steps for the **Docker, Linux & ROS Environment** subsystem (`scalable-ros/ros2-dev:humble-m1` and `scalable-ros/ros2-gui:humble-m2`) so partner teams can integrate without modifying container internals.

---

## 1. Pre-Handoff Verification Entry Point (This Subsystem)
Run the unified acceptance suite from the repository root (PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -File .\docker\scripts\run-acceptance-tests.ps1
```

- Reuses `/usr/local/bin/verify-ros-env.sh`, `/usr/local/bin/verify-ros-gui.sh`, and `/usr/local/bin/verify-ros-gz-bridge.sh` inside the running containers.
- Validates Compose config, M4 hardening (`read_only: true`, `cap_drop: [ALL]`, `no-new-privileges:true`, `127.0.0.1:6080`), UID/GID `1000` volume persistence, noVNC HTTP `200`, `ROS_DOMAIN_ID` isolation (`51` vs `52`), and offline `kubectl kustomize` rendering.

### Completed & Remaining Host Actions
- [x] Authenticated with Docker Hub and ran `docker scout cves --only-severity critical,high` on both images:
  - `scalable-ros/ros2-dev:humble-m1` (`902` packages): `22C / 512H` (`522` from `linux 5.15.0-204.214` kernel headers with no upstream fix; `10H` from Ubuntu Jammy `python3-*` `.deb` packages; `2H` fixable via `apt-get upgrade` in `glibc` `2.35-0ubuntu3.18` and `dbus` `1.12.20-2ubuntu4.1`).
  - `scalable-ros/ros2-gui:humble-m2` (`2,287` packages): `31C / 567H` (`522` from `linux 5.15.0-204.214`; `dbus` already updated during GUI build; remaining `9C / 45H` delta from Ubuntu Jammy `python3-*` and Ruby stdlib packages required by `ros-humble-ros-gz`, `ros-humble-rviz2`, `ign`, and `novnc`).
  - Mitigated at runtime by `USER ros` (`1000:1000`), `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges:true`, and `127.0.0.1`-only port binding.
- [ ] Open `http://127.0.0.1:6080/vnc.html` in a browser and confirm interactive `fluxbox`, `rviz2`, and `ign gazebo` rendering over noVNC.

---

## 2. Backend Control Plane Team Checklist
Contract reference: [backend-execution-contract.md](backend-execution-contract.md) (`[PROPOSED]`).

- [ ] Review and approve the proposed workspace lifecycle states (`PROVISIONING → STARTING → READY → STOPPING → STOPPED | FAILED | DELETING`) and `com.scalableros.workspace_id` label convention.
- [ ] Implement an atomic `ROS_DOMAIN_ID` lease table over the safe Linux portable range **`1–101`** (reserving `0` for standalone local Compose).
- [ ] Inject `ROS_WORKSPACE_ID`, `ROS_DOMAIN_ID`, and `ROS_WORKSPACE_DIR=/home/ros/ros2_ws` at container/Pod creation time.
- [ ] Implement `exec` using direct `argv: string[]` (no `sh -c` concatenation), canonicalized `cwd` restricted to `/home/ros/ros2_ws` or `/tmp`, and an env allowlist that rejects `ROS_DOMAIN_ID`, `ROS_DISTRO`, `PATH`, `LD_PRELOAD`, and `VNC_PASSWORD`.
- [ ] Gate `exec` and proxy sessions on `/usr/local/bin/ros-healthcheck.sh` / `/usr/local/bin/ros-gui-healthcheck.sh` readiness.
- [ ] Enforce `timeoutSeconds`, `maxOutputBytes`, `SIGTERM → SIGKILL` cancellation, and `["/bin/bash", "-l"]` PTY exec for terminal sessions.

---

## 3. Kubernetes / EKS Team Checklist
Compatibility reference: [k8s-validation/](k8s-validation/kustomization.yaml) *(validation-only; not production manifests)* and [docker-ros-subsystem.md](docker-ros-subsystem.md#L150-L185).

- [ ] Author production Deployments/StatefulSets using non-root `runAsNonRoot: true`, `runAsUser: 1000`, `runAsGroup: 1000`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, and `capabilities.drop: ["ALL"]`.
- [ ] Provision per-workspace PVCs (`ReadWriteOnce` EBS `gp3` with `fsGroup: 1000` + `fsGroupChangePolicy: OnRootMismatch`, or EFS Access Point pinned to `1000:1000`).
- [ ] Mount `Memory`-backed `emptyDir` (`sizeLimit: 1Gi`) at `/dev/shm` for `ros-gui` (accounting for the extra `1Gi` inside `limits.memory: 5Gi`) and `emptyDir` volumes for `/tmp`, `/home/ros/.ros`, `.ignition`, `.sdformat`, `.fluxbox`, `.vnc` (`Memory`), `.config`, and `.cache`.
- [ ] Configure `startupProbe`, `readinessProbe`, and `livenessProbe` calling `/usr/local/bin/ros-healthcheck.sh` / `/usr/local/bin/ros-gui-healthcheck.sh`.
- [ ] Enforce default-deny Pod-to-Pod `NetworkPolicy` (because `ROS_DOMAIN_ID` is not a security boundary), expose port `6080` only via `ClusterIP` to the authenticated proxy, configure `ResourceQuota` + kubelet `PodPidsLimit`, and inject per-workspace `ros-gui-vnc-secret` Secrets.
- [ ] Run `kubeconform -strict` or `kubectl apply --dry-run=server` against the target EKS cluster version.

---

## 4. Frontend & Remote Desktop Teams Checklist
- [ ] Connect `FileExplorer.jsx` and `CodeEditor.jsx` to the Backend file API backed by `/home/ros/ros2_ws/{src,build,install,log}`.
- [ ] Connect `Terminal.jsx` to the Backend WebSocket PTY bridge (`["/bin/bash", "-l"]`), and confirm whether the UI will use `xterm.js` (over Backend PTY WebSocket) or `ttyd` as noted in `src/components/Terminal.jsx` line 17.
- [ ] Connect `RemoteDesktop.jsx` to the authenticated TLS WebSocket proxy in front of `ros-gui` port `6080` (`noVNC`), and confirm whether `noVNC` meets latency targets or if a later WebRTC/GPU milestone is needed.
- [ ] Coordinate updating root [README.md](../../README.md) (currently template-only) once frontend/backend integration instructions stabilize.

---

## 5. Milestone 8 Tracking Gate
- [ ] **Backend review:** Sign off on [backend-execution-contract.md](backend-execution-contract.md) with the Backend teammate.
- [ ] **Kubernetes review:** Sign off on [k8s-validation/](k8s-validation/kustomization.yaml) and Section 7 of [docker-ros-subsystem.md](docker-ros-subsystem.md) with the Kubernetes teammate.
- [ ] **Frontend & Remote Desktop alignment:** Confirm `xterm.js`/PTY vs `ttyd` (`Terminal.jsx`) and `noVNC`/WebSocket proxy (`RemoteDesktop.jsx`) requirements.
- [x] **Image CVE scan completed:** Ran `docker scout cves --only-severity critical,high` on `scalable-ros/ros2-dev:humble-m1` (`22C / 512H`) and `scalable-ros/ros2-gui:humble-m2` (`31C / 567H`); results and M4 mitigations recorded in Section 1.
- [x] **Regression baseline locked:** Keep the 11-check [run-acceptance-tests.ps1](../../docker/scripts/run-acceptance-tests.ps1) suite as the pre-merge regression gate (`11/11 PASS`, `exit=0`).
