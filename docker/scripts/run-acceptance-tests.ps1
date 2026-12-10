<#
.SYNOPSIS
    Single repeatable acceptance-test entry point for the Scalable ROS Docker/Linux/ROS subsystem.
.DESCRIPTION
    Reuses existing in-container verification scripts (verify-ros-env.sh, verify-ros-gui.sh,
    verify-ros-gz-bridge.sh) and runs host-side Compose, hardening, persistence, noVNC HTTP,
    ROS_DOMAIN_ID isolation, and offline Kustomize checks without modifying workspace data.
#>
[CmdletBinding()]
param(
    [string]$ComposeFile = '',
    [switch]$SkipIsolation,
    [switch]$SkipK8s
)

$ErrorActionPreference = 'Stop'
if (-not $ComposeFile) {
    $ComposeFile = Join-Path $PSScriptRoot '..\docker-compose.yml'
}
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$ComposePath = (Resolve-Path $ComposeFile).Path
$K8sDir = Join-Path $RepoRoot 'docs\architecture\k8s-validation'

$Results = [System.Collections.Generic.List[object]]::new()

function Add-Result {
    param(
        [string]$Name,
        [ValidateSet('PASS', 'FAIL', 'SKIPPED')]
        [string]$Status,
        [string]$Details
    )
    $Results.Add([PSCustomObject]@{
        Check   = $Name
        Status  = $Status
        Details = $Details
    })
    $color = switch ($Status) {
        'PASS'    { 'Green' }
        'FAIL'    { 'Red' }
        'SKIPPED' { 'Yellow' }
    }
    Write-Host ("[{0}] {1} - {2}" -f $Status, $Name, $Details) -ForegroundColor $color
}

function Invoke-Native {
    param([scriptblock]$Command)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $Command 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    return [PSCustomObject]@{
        ExitCode = $code
        Output   = ($out | Out-String).Trim()
    }
}

Write-Host "=== Scalable ROS Subsystem Acceptance Tests ===" -ForegroundColor Cyan
Write-Host "Compose file: $ComposePath"

# 1. Compose configuration validation
$res = Invoke-Native { docker compose -f $ComposePath --profile gui config --quiet }
if ($res.ExitCode -eq 0) {
    Add-Result 'Compose config (--profile gui)' 'PASS' 'exit=0'
} else {
    Add-Result 'Compose config (--profile gui)' 'FAIL' "exit=$($res.ExitCode): $($res.Output)"
}

# 2. Container health, M4 hardening, and localhost-only noVNC port binding
$inspectWs = Invoke-Native { docker inspect scalable-ros-ws }
$inspectGui = Invoke-Native { docker inspect scalable-ros-gui }

if ($inspectWs.ExitCode -eq 0) {
    $wsObj = ($inspectWs.Output | ConvertFrom-Json)[0]
    $wsOk = ($wsObj.State.Status -eq 'running') -and
            ($wsObj.State.Health.Status -eq 'healthy') -and
            ($wsObj.Config.User -eq 'ros') -and
            ($wsObj.HostConfig.ReadonlyRootfs -eq $true) -and
            (($wsObj.HostConfig.CapDrop -join ',') -eq 'ALL') -and
            (($wsObj.HostConfig.SecurityOpt -join ',') -match 'no-new-privileges:true')
    $wsDetail = "$($wsObj.State.Status)|$($wsObj.State.Health.Status)|$($wsObj.Config.User)|ro=$($wsObj.HostConfig.ReadonlyRootfs)|capDrop=$($wsObj.HostConfig.CapDrop -join ',')"
    Add-Result 'ros-workspace health & hardening' ($(if ($wsOk) { 'PASS' } else { 'FAIL' })) $wsDetail
} else {
    Add-Result 'ros-workspace health & hardening' 'FAIL' $inspectWs.Output
}

if ($inspectGui.ExitCode -eq 0) {
    $guiObj = ($inspectGui.Output | ConvertFrom-Json)[0]
    $bindings6080 = $guiObj.NetworkSettings.Ports.'6080/tcp'
    $hostBind = if ($bindings6080 -and $bindings6080.Count -gt 0) { "$($bindings6080[0].HostIp):$($bindings6080[0].HostPort)" } else { 'unbound' }
    $guiOk = ($guiObj.State.Status -eq 'running') -and
             ($guiObj.State.Health.Status -eq 'healthy') -and
             ($guiObj.Config.User -eq 'ros') -and
             ($guiObj.HostConfig.ReadonlyRootfs -eq $true) -and
             (($guiObj.HostConfig.CapDrop -join ',') -eq 'ALL') -and
             (($guiObj.HostConfig.SecurityOpt -join ',') -match 'no-new-privileges:true') -and
             ($hostBind -match '^127\.0\.0\.1:\d+$')
    $guiDetail = "$($guiObj.State.Status)|$($guiObj.State.Health.Status)|$($guiObj.Config.User)|ro=$($guiObj.HostConfig.ReadonlyRootfs)|port=$hostBind"
    Add-Result 'ros-gui health, hardening & localhost binding' ($(if ($guiOk) { 'PASS' } else { 'FAIL' })) $guiDetail
} else {
    Add-Result 'ros-gui health, hardening & localhost binding' 'FAIL' $inspectGui.Output
}

# 3. Read-only rootfs write rejection & shared persistent volume UID/GID 1000 check
$roProbe = Invoke-Native { docker exec scalable-ros-ws bash -c 'touch /usr/acceptance_ro_probe' }
if ($roProbe.ExitCode -ne 0 -and $roProbe.Output -match 'Read-only file system') {
    Add-Result 'Read-only rootfs write rejection' 'PASS' 'Write to /usr rejected'
} else {
    Add-Result 'Read-only rootfs write rejection' 'FAIL' "exit=$($roProbe.ExitCode): $($roProbe.Output)"
}

$marker = "/home/ros/ros2_ws/.acceptance_perm_$([guid]::NewGuid().ToString('N').Substring(0,8))"
$permWrite = Invoke-Native { docker exec scalable-ros-ws bash -c "touch '$marker' && stat -c '%u:%g' '$marker'" }
$permCross = Invoke-Native { docker exec scalable-ros-gui bash -c "test -f '$marker' && rm -f '$marker'" }
if ($permWrite.ExitCode -eq 0 -and $permWrite.Output.Trim() -eq '1000:1000' -and $permCross.ExitCode -eq 0) {
    Add-Result 'Workspace persistence & UID/GID 1000 sharing' 'PASS' 'Created in ws, verified & cleaned in gui'
} else {
    $null = Invoke-Native { docker exec scalable-ros-ws rm -f $marker }
    Add-Result 'Workspace persistence & UID/GID 1000 sharing' 'FAIL' "write=$($permWrite.Output) crossExit=$($permCross.ExitCode)"
}

# 4. M1 headless ROS 2 + colcon smoke verification (reused script)
$m1 = Invoke-Native { docker exec scalable-ros-ws /usr/local/bin/verify-ros-env.sh }
if ($m1.ExitCode -eq 0) {
    Add-Result 'M1 verify-ros-env.sh' 'PASS' 'exit=0'
} else {
    Add-Result 'M1 verify-ros-env.sh' 'FAIL' "exit=$($m1.ExitCode): $($m1.Output)"
}

# 5. M2 GUI, Gazebo, RViz2, Xvfb & noVNC verification (reused script + HTTP check)
$m2 = Invoke-Native { docker exec scalable-ros-gui /usr/local/bin/verify-ros-gui.sh }
if ($m2.ExitCode -eq 0) {
    Add-Result 'M2 verify-ros-gui.sh' 'PASS' 'exit=0'
} else {
    Add-Result 'M2 verify-ros-gui.sh' 'FAIL' "exit=$($m2.ExitCode): $($m2.Output)"
}

try {
    $httpCode = (Invoke-WebRequest -Uri 'http://127.0.0.1:6080/vnc.html' -UseBasicParsing -TimeoutSec 5).StatusCode
    if ($httpCode -eq 200) {
        Add-Result 'noVNC localhost HTTP endpoint' 'PASS' 'HTTP 200 on 127.0.0.1:6080'
    } else {
        Add-Result 'noVNC localhost HTTP endpoint' 'FAIL' "HTTP $httpCode"
    }
} catch {
    Add-Result 'noVNC localhost HTTP endpoint' 'FAIL' $_.Exception.Message
}

# 6. M3-A ROS 2 + Gazebo Fortress bridge & temp workspace build (reused script)
$m3a = Invoke-Native { docker exec scalable-ros-gui /usr/local/bin/verify-ros-gz-bridge.sh }
if ($m3a.ExitCode -eq 0) {
    Add-Result 'M3-A verify-ros-gz-bridge.sh' 'PASS' 'exit=0'
} else {
    Add-Result 'M3-A verify-ros-gz-bridge.sh' 'FAIL' "exit=$($m3a.ExitCode): $($m3a.Output)"
}

# 7. M6 ROS_DOMAIN_ID same-domain discovery vs cross-domain isolation
if ($SkipIsolation) {
    Add-Result 'M6 ROS_DOMAIN_ID isolation' 'SKIPPED' 'Skipped by -SkipIsolation'
} else {
    $isoNet = "m7-iso-net-$([guid]::NewGuid().ToString('N').Substring(0,6))"
    $isoPub = "m7-pub-$([guid]::NewGuid().ToString('N').Substring(0,6))"
    $netCreate = Invoke-Native { docker network create $isoNet }
    if ($netCreate.ExitCode -ne 0) {
        Add-Result 'M6 ROS_DOMAIN_ID isolation' 'FAIL' "Could not create temp network: $($netCreate.Output)"
    } else {
        try {
            $pubStart = Invoke-Native {
                docker run -d --rm --name $isoPub --network $isoNet `
                    --read-only --cap-drop=ALL --security-opt no-new-privileges:true `
                    --tmpfs /tmp:rw,nosuid,nodev,exec,size=64m `
                    --tmpfs /home/ros/.ros:rw,nosuid,nodev,uid=1000,gid=1000,size=64m `
                    -e ROS_DOMAIN_ID=51 scalable-ros/ros2-dev:humble-m1 `
                    bash -c "source /opt/ros/humble/setup.bash && exec ros2 topic pub -r 5 /m7_iso_topic std_msgs/msg/String '{data: domain-51-ok}'"
            }
            Start-Sleep -Seconds 3
            $sameDom = Invoke-Native {
                docker run --rm --network $isoNet `
                    --read-only --cap-drop=ALL --security-opt no-new-privileges:true `
                    --tmpfs /tmp:rw,nosuid,nodev,exec,size=64m `
                    --tmpfs /home/ros/.ros:rw,nosuid,nodev,uid=1000,gid=1000,size=64m `
                    -e ROS_DOMAIN_ID=51 scalable-ros/ros2-dev:humble-m1 `
                    bash -c "source /opt/ros/humble/setup.bash && timeout 15s ros2 topic echo /m7_iso_topic --once"
            }
            $diffDom = Invoke-Native {
                docker run --rm --network $isoNet `
                    --read-only --cap-drop=ALL --security-opt no-new-privileges:true `
                    --tmpfs /tmp:rw,nosuid,nodev,exec,size=64m `
                    --tmpfs /home/ros/.ros:rw,nosuid,nodev,uid=1000,gid=1000,size=64m `
                    -e ROS_DOMAIN_ID=52 scalable-ros/ros2-dev:humble-m1 `
                    bash -c "source /opt/ros/humble/setup.bash && sleep 2 && ros2 topic list && timeout 5s ros2 topic echo /m7_iso_topic std_msgs/msg/String --once"
            }
            if ($pubStart.ExitCode -eq 0 -and $sameDom.ExitCode -eq 0 -and $sameDom.Output -match 'domain-51-ok' -and $diffDom.ExitCode -eq 124 -and $diffDom.Output -notmatch '/m7_iso_topic') {
                Add-Result 'M6 ROS_DOMAIN_ID isolation (51 vs 52)' 'PASS' 'Same-domain received; cross-domain isolated (exit=124)'
            } else {
                Add-Result 'M6 ROS_DOMAIN_ID isolation (51 vs 52)' 'FAIL' "sameExit=$($sameDom.ExitCode) diffExit=$($diffDom.ExitCode)"
            }
        } finally {
            $null = Invoke-Native { docker rm -f $isoPub }
            $null = Invoke-Native { docker network rm $isoNet }
        }
    }
}

# 8. M5 Offline Kustomize manifest build check
if ($SkipK8s) {
    Add-Result 'M5 Kustomize validation manifest build' 'SKIPPED' 'Skipped by -SkipK8s'
} elseif (-not (Get-Command kubectl -ErrorAction SilentlyContinue)) {
    Add-Result 'M5 Kustomize validation manifest build' 'SKIPPED' 'kubectl not found on PATH'
} else {
    $k8sRes = Invoke-Native { kubectl kustomize $K8sDir }
    if ($k8sRes.ExitCode -eq 0) {
        Add-Result 'M5 Kustomize validation manifest build' 'PASS' 'kubectl kustomize exit=0'
    } else {
        Add-Result 'M5 Kustomize validation manifest build' 'FAIL' "exit=$($k8sRes.ExitCode): $($k8sRes.Output)"
    }
}

Write-Host "`n=== Acceptance Summary ===" -ForegroundColor Cyan
$Results | Format-Table -AutoSize

$failed = @($Results | Where-Object { $_.Status -eq 'FAIL' }).Count
if ($failed -gt 0) {
    Write-Host "Acceptance suite FAILED ($failed failed check(s))." -ForegroundColor Red
    exit 1
}

Write-Host "Acceptance suite PASSED." -ForegroundColor Green
exit 0
