# [PROPOSED] Multi-Tenant `ROS_DOMAIN_ID` Isolation & Backend Execution Contract

> **Status:** Proposed interface specification owned by the **Docker, Linux & ROS Environment** subsystem.
>
> **Scope:** Container-side runtime guarantees and API-neutral contract for the **Backend Control Plane** and **Kubernetes/EKS** teams. All proposed field names, limits, and lifecycle states require joint sign-off with the Backend team before implementation.

---

## 1. Multi-Tenant `ROS_DOMAIN_ID` Isolation Contract

### 1.1 Supported Domain Range & Allocation Policy
- **Installed ROS 2 / RMW:** ROS 2 Humble (`rmw_fastrtps_cpp`, Fast DDS).
- **Safe Portable Domain Range:** **`0–101`** (102 domains).
  - Under DDS RTPS port mapping (`7400 + 250 * domain_id + ...`), domains `0–101` remain below Linux's default ephemeral port range (`32768–60999`). Domains `102–232` risk ephemeral port collisions on Linux hosts, and values `>232` exceed 16-bit UDP ports.
- **Allocation & Release Policy (`[PROPOSED]`):**
  - Domain **`0`** is reserved for single-tenant local Docker Compose development (`docker/.env.example`).
  - Domains **`1–101`** are managed by the **Backend Control Plane** using an atomic lease store (e.g., PostgreSQL row lock / unique index on active `ros_domain_id`).
  - **Acquire:** Allocated atomically when a workspace transitions from `PROVISIONING` to `STARTING`. If all `1–101` leases are active on a shared L2 segment, provisioning returns a capacity/conflict error unless pods are isolated at the network layer (`NetworkPolicy`).
  - **Retain:** Kept pinned across `STOPPED` → `STARTING` restarts for the lifetime of the workspace.
  - **Release:** Returned to the pool only after the workspace container/Pod is confirmed deleted (`DELETING` → removed) or its lease expires cleanly.

### 1.2 Propagation & Consistency Guarantees
- The Backend injects `ROS_DOMAIN_ID=<leased_id>` and `ROS_WORKSPACE_ID=<workspace_id>` as container/Pod-level environment variables at creation time.
- All processes started inside the container (`ros2`, `ros2 launch`, `ros_gz_bridge parameter_bridge`, `rviz2`, interactive shells) inherit `ROS_DOMAIN_ID` from the container environment.
- **Override Prevention:** The Backend exec environment allowlist **MUST NOT** permit caller-supplied `ROS_DOMAIN_ID` overrides on `exec` requests.

### 1.3 Security Boundary Warning
> **`ROS_DOMAIN_ID` is NOT a security boundary.**
>
> `ROS_DOMAIN_ID` only partitions DDS discovery and topic traffic by UDP port offset. Any user with shell access inside a container on a shared L2 network could manually export another `ROS_DOMAIN_ID` unless network-level isolation is enforced. True multi-tenant security requires Kubernetes `NetworkPolicy` (Pod-to-Pod deny), per-workspace containers/Pods, separate PVCs, and Backend authentication/authorization.

---

## 2. `[PROPOSED]` Backend Execution Contract (API-Neutral)

### 2.1 Workspace Identity & Lifecycle States
- **Identifiers:**
  - `workspaceId`: Unique immutable workspace ID (UUIDv4 or URL-safe slug `[a-z0-9-]+`).
  - Container / Pod labels: `com.scalableros.managed=true`, `com.scalableros.workspace_id=<workspaceId>`, `com.scalableros.role=workspace|workspace-gui`.
- **Lifecycle States (`[PROPOSED]`):**
  `PROVISIONING` → `STARTING` → `READY` (probe passing) → `STOPPING` → `STOPPED` | `FAILED` | `DELETING`.

### 2.2 Authorization & Target Resolution
- Before any `exec`, file operation, or noVNC proxy session, the Backend MUST verify caller authorization against `workspaceId` and resolve the target container/Pod exclusively by managed label (`com.scalableros.managed=true` + `com.scalableros.workspace_id=<workspaceId>`).
- Exec requests MUST be rejected (`WORKSPACE_NOT_READY`) until `/usr/local/bin/ros-healthcheck.sh` (or `/usr/local/bin/ros-gui-healthcheck.sh` for GUI workspaces) passes.

### 2.3 Execution Request Contract (`[PROPOSED]`)
```json
{
  "workspaceId": "ws-01j9...",
  "requestId": "req-9f3a...",
  "argv": ["colcon", "build", "--symlink-install"],
  "cwd": "/home/ros/ros2_ws",
  "env": {
    "RCUTILS_COLORIZED_OUTPUT": "1"
  },
  "timeoutSeconds": 120,
  "maxOutputBytes": 2097152
}
```
- **Safe Command Execution (`argv`):**
  - Backend MUST pass `argv` directly to the Docker Exec / Kubernetes Exec API **without** concatenating untrusted user input into `sh -c "..."` or `bash -c "..."`.
  - Interactive PTY terminal sessions (for `Terminal.jsx`) MUST spawn `["/bin/bash", "-l"]` directly via a PTY exec stream.
- **Working Directory (`cwd`) Restrictions:**
  - Canonicalize `cwd` (resolve `..` and symlinks) and restrict execution to `/home/ros/ros2_ws` (or subdirectories) and `/tmp`. Reject any path outside those roots.
- **Environment Allowlist:**
  - **Allowed (`[PROPOSED]`):** `RCUTILS_COLORIZED_OUTPUT`, `RCUTILS_LOGGING_BUFFERED_STREAM`, `COLCON_DEFAULTS_FILE`, `LIBGL_ALWAYS_SOFTWARE`, `TERM`.
  - **Forbidden:** `ROS_DOMAIN_ID`, `ROS_DISTRO`, `ROS_WORKSPACE_DIR`, `HOME`, `USER`, `PATH`, `LD_PRELOAD`, `LD_LIBRARY_PATH`, `VNC_PASSWORD`.

### 2.4 Streaming, Limits, Timeouts, Cancellation & Crash Behavior
- **Output & Log Correlation:** Stream `stdout`/`stderr` chunks tagged with `workspaceId` and `requestId`; enforce `maxOutputBytes` (e.g., `2 MiB`) with an explicit truncation notice rather than buffering unbounded output in Backend memory.
- **Timeouts & Cancellation:** On `timeoutSeconds` expiry or client cancellation, send `SIGTERM` to the exec process group, wait a short grace period (e.g., `5s`), then send `SIGKILL`; return exit code (`124` on timeout) and termination reason.
- **Container Crash & Recovery:**
  - Container PID 1 uses `/usr/bin/tini` for clean signal forwarding and zombie reaping.
  - If a container crashes (e.g., OOMKilled under `2Gi`/`4Gi` limits), `/home/ros/ros2_ws` remains preserved on the persistent volume/PVC; on restart, `ros-entrypoint.sh` re-verifies `src/`, `build/`, `install/`, `log/` and `ros-gui-entrypoint.sh` clears stale `/tmp/.X*-lock` files.
  - Ephemeral `tmpfs`/`emptyDir` state (`/tmp`, `.ros`, `.ignition`, `.vnc`) is intentionally reset on container replacement.

### 2.5 Storage Attachment & Isolation
- Each workspace receives its own dedicated persistent volume mounted at `/home/ros/ros2_ws` (owned by UID/GID `1000`).
- Volumes MUST NEVER be shared across different tenants' `workspaceId`s.

---

## 3. Kubernetes Handoff Requirements (Validating Against `docs/architecture/k8s-validation/`)

The manifests under [docs/architecture/k8s-validation/](file:///c:/Users/sahoo/OneDrive/Desktop/cloud%20native/docs/architecture/k8s-validation/kustomization.yaml) are **validation-only compatibility examples** (not production deployments). When implementing production Kubernetes/EKS manifests, the Kubernetes team should provide:

1. **Per-Workspace Environment Injection:** Pod `env` / `ConfigMap` supplying `ROS_WORKSPACE_ID`, leased `ROS_DOMAIN_ID`, and `ROS_WORKSPACE_DIR=/home/ros/ros2_ws`.
2. **Per-Workspace Persistent Storage:** Dedicated `PersistentVolumeClaim` (`ReadWriteOnce` EBS `gp3`) per workspace Pod with Pod `fsGroup: 1000` + `fsGroupChangePolicy: OnRootMismatch` (or EFS Access Point pinned to `1000:1000` if RWX is explicitly approved).
3. **Resource Quotas & Concurrency Caps:** Namespace `ResourceQuota` and `LimitRange` sized for `ros-workspace` (`500m–2 CPU`, `512Mi–2Gi`) and `ros-gui` (`1–4 CPU`, `2Gi–5Gi` including `1Gi` `/dev/shm` `Memory`-backed `emptyDir`), plus node-level kubelet `PodPidsLimit` (`256`/`512`).
4. **Network Isolation (`NetworkPolicy`):**
   - Deny all Pod-to-Pod ingress and egress between workspace Pods (enforcing true tenant isolation beyond `ROS_DOMAIN_ID`).
   - Allow ingress to port `6080` (`ros-gui`) **only** from the authenticated Backend/Ingress proxy Pod/namespace.
5. **Secrets & Authenticated Access:** Generate a unique Kubernetes `Secret` (`ros-gui-vnc-secret`) per GUI workspace (`secretKeyRef` -> `VNC_PASSWORD`), keep `Service` as `ClusterIP`, and terminate TLS/JWT auth at the Backend/Ingress proxy.
6. **Lifecycle Cleanup:** Terminate idle Pods cleanly via `SIGTERM` (`tini` handles graceful shutdown) and apply the platform PVC retention/deletion policy when a workspace is deleted.
