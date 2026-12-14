<#
autostart.ps1 -- on the Windows of a computer of the lab (VirtualBox): its VMs started by themselves after the
computer starts (a power cut: the computers power on again by themselves, the VMs did not). docs/ODIGIES_ERGASTIRIO.md §10.

  powershell -ExecutionPolicy Bypass -File .\autostart.ps1 -Install -Order "db1,db2;OracleLinux9;k3s1,k3s2,k3s3"
  powershell -ExecutionPolicy Bypass -File .\autostart.ps1 -Install -Order "em1;rac1,rac2;db3"
  powershell -ExecutionPolicy Bypass -File .\autostart.ps1 -Install -Order "racdr"
  powershell -ExecutionPolicy Bypass -File .\autostart.ps1 -Remove
  powershell -ExecutionPolicy Bypass -File .\autostart.ps1 -Order "db1,db2" -Now -WaitNetworkSec 0     (a try, now)

-Order: one string, the groups in their order with ';' between them (powershell -File passes "a","b" as one
"a,b": the lesson of vms.ps1), the VMs of a group with ','; a group starts together, then -DelaySec (120) before the
next group (the databases first, then what uses them). A VM that runs already is left.
-Install: a task of the Task Scheduler, "VirtualBox VMs autostart", at the start of the computer, as this user (the
VMs of VirtualBox belong to the user that made them), even when nobody logs in: so Windows asks the password of this
user once (Get-Credential, kept by Windows, never in a file). Its log: autostart.log beside this file.
-Install also: never asleep on the power cable (powercfg: no standby, no hibernate on AC). A computer asleep with its
VMs running froze them all for hours (the DR site, 11/12: 3 hours; journald killed by its watchdog, ssh black);
-KeepSleep leaves the power settings as they are.
#>
param(
  [string]$Order,
  [int]$DelaySec = 120,
  [int]$WaitNetworkSec = 60,
  [switch]$Install,
  [switch]$Remove,
  [switch]$Now,
  [switch]$KeepSleep
)
$ErrorActionPreference = 'Stop'
$TaskName = 'VirtualBox VMs autostart'
$vbox = Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
$log = Join-Path $PSScriptRoot 'autostart.log'
# (a log that cannot be written -- another run holds it -- never stops the start of the VMs)
function Log($m) {
  $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') [$PID] $m"
  Write-Host $line
  try { Add-Content -Path $log -Value $line -ErrorAction Stop } catch { }
}

if ($Remove) {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  Write-Host "== the task '$TaskName' removed"
  exit 0
}
if (-not $Order) { throw 'the VMs: -Order "db1,db2;OracleLinux9;k3s1,k3s2,k3s3"' }
if (-not (Test-Path $vbox)) { throw "no VBoxManage: $vbox" }
$groups = @($Order -split ';' | Where-Object { $_.Trim() } | ForEach-Object { , @($_ -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) })
$known = @(& $vbox list vms | ForEach-Object { if ($_ -match '^"(.+)" \{') { $Matches[1] } })
foreach ($g in $groups) { foreach ($v in $g) { if ($known -notcontains $v) { throw "no VM '$v' in VirtualBox (VBoxManage list vms: $($known -join ', '))" } } }

if ($Install) {
  $cred = Get-Credential -UserName "$env:USERDOMAIN\$env:USERNAME" -Message "The password of $env:USERNAME (the task runs as this user, also without a login)"
  $arg = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Now -DelaySec $DelaySec -WaitNetworkSec $WaitNetworkSec -Order `"$Order`""
  $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg -WorkingDirectory $PSScriptRoot
  $trigger = New-ScheduledTaskTrigger -AtStartup
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -ExecutionTimeLimit (New-TimeSpan -Hours 1)
  Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -RunLevel Highest `
    -User $cred.UserName -Password $cred.GetNetworkCredential().Password -Force | Out-Null
  Remove-Variable cred
  Write-Host "== the task '$TaskName': at the start of the computer, as $env:USERNAME"
  Write-Host "   the order: $($groups | ForEach-Object { '[' + ($_ -join ' ') + ']' })  ($DelaySec s between the groups)"
  Write-Host "   a try now: Start-ScheduledTask -TaskName '$TaskName'; its log: $log"
  if (-not $KeepSleep) {
    & powercfg /change standby-timeout-ac 0
    & powercfg /change hibernate-timeout-ac 0
    Write-Host "== never asleep on the power cable (powercfg standby/hibernate AC: 0); the screen may still go dark"
  }
  exit 0
}

if (-not $Now) { throw 'what to do: -Install, -Remove, or -Now (start them now)' }
# one run at a time: the restarts of the updates of Windows started two of them a minute apart (one started db3 and
# its log was lost: the other wrote "db3 runs already")
$mutex = New-Object System.Threading.Mutex($false, 'Global\VirtualBoxVmsAutostart')
if (-not $mutex.WaitOne(0)) { Log '== another autostart runs: this one leaves it'; exit 0 }
Log "== autostart: $($groups | ForEach-Object { '[' + ($_ -join ' ') + ']' })"
Start-Sleep -Seconds $WaitNetworkSec     # (the network and the services of Windows first, after a start of the computer)
$i = 0
foreach ($g in $groups) {
  $i++
  foreach ($v in $g) {
    $state = (& $vbox showvminfo $v --machinereadable | Select-String '^VMState="(.+)"').Matches[0].Groups[1].Value
    if ($state -eq 'running') {
      $since = (& $vbox showvminfo $v --machinereadable | Select-String '^VMStateChangeTime="(.+)"').Matches[0].Groups[1].Value
      $local = try { ([datetime]::Parse($since.Substring(0, [Math]::Min(19, $since.Length)), $null, 'AdjustToUniversal,AssumeUniversal')).ToLocalTime().ToString('HH:mm:ss') } catch { $since }
      Log "   $v runs already (since $local)"; continue
    }
    & $vbox startvm $v --type headless | Out-Null
    if ($LASTEXITCODE -eq 0) { Log "   $v started (headless; it was $state)" } else { Log "   $v FAILED to start (exit $LASTEXITCODE)" }
  }
  if ($i -lt $groups.Count) { Log "   $DelaySec s"; Start-Sleep -Seconds $DelaySec }
}
Log '== done'
