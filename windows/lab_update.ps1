# lab_update.ps1 -- after a merge, everything of the Windows PC at once, as k8s/lab_update.sh is for forms1: for each
# project git pull; what changed of it since its last update here, done, in order; at the end the services asked
# whether they answer. As an administrator (the mm-api is a service of Windows, the backup of the database too):
#
#   powershell -ExecutionPolicy Bypass -File C:\Users\chris\eclipse-workspace\bank\windows\lab_update.ps1
#   ... -Only mm,bank        only these (mm, bank, propo, ee)
#   ... -Force mm            all of its steps, though nothing changed
#   ... -Check               only: do the services answer? (what is down started first)
#   ... -NoStart             what is down only said, not started
#   ... -FormsHost 192.168.178.165   where the Forms and Reports Servers listen (else: HOST of forms_env.cmd)
#   ... -DryRun              what it would do, nothing done (git pull too: not done)
#   ... -SqlPlus C:\app\chris\product\21c\dbhomeXE\bin\sqlplus.exe     another SQL*Plus (that of -DbHome broken)
#
# The projects, under -Root (C:\Users\chris\eclipse-workspace):
#   mini-market      db/: a backup first (db\backup.ps1), then INSTALL.sql through the wallet (/@MM_DB, no password)
#                    and MM_CHECK.sql; api/: the service mm-api built and restarted (api\install_service.ps1);
#                    forms/ (or db/MM_TEXT.sql): forms\build_forms.ps1; reports/: reports\build_reports.ps1
#   bank             db/: INSTALL.sql in FREEPDB1 (the user BANK: its password asked here, hidden, never written)
#   PROPOApplication anything: start-all.bat silent (its containers built again where they changed, and started)
#   esoda-exoda      db/: INSTALL.sql in FREEPDB1 (the user EE: its password asked here, hidden, never written; the
#                    user made once, as SYSTEM: db\CREATE_USER.sql); its ee-api: later (not yet a service here)
# What was done is remembered in %USERPROFILE%\.lab_update\<project> (its commit): a project that did not change since
# is left as it is; one that failed half-way is done again the next time. A step that fails stops it (nothing after).
# At the end (and with -Check) each service asked; one that is down started, then asked again: the mm-api (the
# service of Windows), PROPO (start-all.bat silent), the Forms and Reports Servers (WebLogic: retro\oracle\windows\
# start_forms.cmd of PROPOApplication: AdminServer, WLS_FORMS, WLS_REPORTS, only those not answering; up to minutes).
# The forms and the reports need no restart of the Forms and Reports Servers: a new .fmx or .rdf is read at its
# next opening (the open forms closed first). The SQL*Plus: the first that runs of -SqlPlus, the one of -DbHome, the
# others of C:\app\<user>\product\...\bin (the one of -DbHome has been found emptied to 0 bytes: "This app can't
# run on your PC"). This file is ASCII on purpose: Windows PowerShell 5 reads a file without BOM as ANSI.
param(
  [string]$Root = 'C:\Users\chris\eclipse-workspace',
  [string[]]$Only = @(),
  [string[]]$Force = @(),
  [switch]$Check,
  [switch]$DryRun,
  [switch]$NoBackup,
  [switch]$NoStart,
  [string]$FormsHost = '',
  [string]$SqlPlus = '',
  [string]$DbHome = 'C:\app\chris\product\26ai\dbhomeFree',
  [string]$Domain = 'C:\Oracle\Middleware\Oracle_Home\user_projects\domains\forms_domain',
  [string]$Service = 'FREEPDB1',
  [string]$State = (Join-Path $env:USERPROFILE '.lab_update')
)
$ErrorActionPreference = 'Stop'

# the projects: (name, folder, the address that answers)
$Projects = [ordered]@{
  'bank'  = @{ Dir = 'bank'; Url = '' }
  'mm'    = @{ Dir = 'mini-market'; Url = 'http://localhost:8300/api/health' }
  'propo' = @{ Dir = 'PROPOApplication'; Url = 'http://localhost:3000/' }
  'ee'    = @{ Dir = 'esoda-exoda'; Url = '' }
}
# besides them, the Forms and Reports Servers of the PC (the forms and the reports of the mini market). WLS_FORMS and
# WLS_REPORTS listen on one address only, the one of the PC in the network (netstat: 192.168.178.165:9001, not
# 127.0.0.1): the HOST of forms_env.cmd of PROPOApplication, where start_forms.cmd reads it too
if (-not $FormsHost) {
  $envCmd = Join-Path $Root "$($Projects['propo'].Dir)\retro\oracle\windows\forms_env.cmd"
  if (Test-Path $envCmd) {
    $m = Select-String -Path $envCmd -Pattern '^\s*set\s+"?HOST=([^"\s]+)' | Select-Object -First 1
    if ($m) { $FormsHost = $m.Matches[0].Groups[1].Value }
  }
  if (-not $FormsHost) { $FormsHost = 'localhost' }
}
$Servers = @(@('forms', "http://${FormsHost}:9001/forms/frmservlet"), @('reports', "http://${FormsHost}:9012/reports/rwservlet/showenv"))

function Say([string]$t) { Write-Host $t }
function Die([string]$t) { Write-Host "== $t" -ForegroundColor Red; exit 1 }

function Test-Admin {
  $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# an address: 200 (asked again for up to a minute: a service just restarted may still be starting; $tries 1: once)
function Probe([string]$url, [int]$tries = 7) {
  $code = 0
  for ($i = 1; $i -le $tries; $i++) {
    try {
      $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 5
      if ($r.StatusCode -eq 200) { return 200 }
    } catch {
      $code = 0
      if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
    }
    if ($i -lt $tries) { Start-Sleep -Seconds 10 }
  }
  return $code
}

# a service down: started (its name: mm, propo, forms, reports); its starter's own output shown
function Start-Down([string]$name) {
  $propo = Join-Path $Root $Projects['propo'].Dir
  $how = switch ($name) {
    'mm' { 'the service mm-api (Start-Service)' }
    'propo' { "start-all.bat silent ($propo)" }
    default { "start_forms.cmd ($propo\retro\oracle\windows): the WebLogic of the forms and the reports" }
  }
  Say "   $name does not answer: starting it -- $how"
  if ($DryRun) { return }
  # (| Out-Host: the output of a program inside a function would be part of what the function gives back -- here
  # of Check-All, a number -- and never shown)
  try {
    switch ($name) {
      'mm' { Start-Service -Name 'mm-api' }
      'propo' { Push-Location $propo; try { & cmd /c 'start-all.bat silent' 2>&1 | Out-Host } finally { Pop-Location } }
      default { & cmd /c ('"' + (Join-Path $propo 'retro\oracle\windows\start_forms.cmd') + '"') 2>&1 | Out-Host }
    }
    if ($name -ne 'mm' -and $LASTEXITCODE) { Say "   ($name`: its starter ended with $LASTEXITCODE -- its lines above)" }
  } catch { Say "   (could not start $name`: $($_.Exception.Message))" }
}

function Check-All {
  Say ''
  Say '== the services'
  $fails = 0
  $list = @()
  foreach ($p in $Want) { if ($Projects[$p].Url) { $list += , @($p, $Projects[$p].Url) } }
  if ($Want -contains 'mm') { $list += $Servers }
  # what is down started first (the forms and the reports: one start_forms.cmd for both)
  $started = @{}
  foreach ($x in $list) {
    if ($NoStart) { break }
    if ((Probe $x[1] 1) -eq 200) { continue }
    $key = if ($x[0] -in 'forms', 'reports') { 'weblogic' } else { $x[0] }
    if ($started.ContainsKey($key)) { continue }
    $started[$key] = $true
    Start-Down $x[0]
  }
  if ($DryRun -and $started.Count) { Say '== (dry run: nothing started)'; return 0 }
  foreach ($x in $list) {
    $code = Probe $x[1]
    if ($code -eq 200) { Say ('   {0,-8} OK    {1}' -f $x[0], $x[1]) }
    else { Say ('   {0,-8} FAIL  {1} ({2})' -f $x[0], $x[1], $code); $fails++ }
  }
  if ($fails -eq 0) { Say '== all answer' } else { Say "== $fails do not answer" }
  return $fails
}

# a SQL*Plus that runs: not empty, and it says its version
function Find-SqlPlus {
  $c = @()
  if ($SqlPlus) { $c += $SqlPlus }
  $c += (Join-Path $DbHome 'bin\sqlplus.exe')
  $c += @(Get-ChildItem -Path 'C:\app\*\product\*\*\bin\sqlplus.exe' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
  foreach ($f in $c) {
    if (-not (Test-Path $f)) { continue }
    if ((Get-Item $f).Length -eq 0) { Say "   (SQL*Plus $f`: 0 bytes, broken)"; continue }
    try { $v = & $f -V 2>&1 | Out-String } catch { $v = '' }
    if ($v -match 'SQL\*Plus') { return $f }
    Say "   (SQL*Plus $f`: does not run)"
  }
  Die 'no SQL*Plus that runs: -SqlPlus <its path> (e.g. of another Oracle home)'
}

# a script in a folder, with SQL*Plus; its last line must be $ok. $login: /@ALIAS (the wallet), or user@service with
# its password given here (into SQL*Plus by its input, never on the command line)
function Run-Sql([string]$dir, [string]$login, [string]$script, [string]$ok, [Security.SecureString]$pw) {
  Say "== $login @$script ($dir)"
  if ($DryRun) { return }
  $env:NLS_LANG = 'GREEK_GREECE.AL32UTF8'
  $env:TNS_ADMIN = "$Domain\config\fmwconfig"
  Push-Location $dir
  try {
    $in = "@$script`n"
    if ($pw) {
      $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pw)
      try { $in = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) + "`n" + $in }
      finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
    }
    $out = @($in | & $script:Sqlplus -L $login 2>&1 | ForEach-Object { "$_" })
    $in = $null
  } finally { Pop-Location }
  $out | Select-Object -Last 3 | ForEach-Object { Say "   $_" }
  if (-not ($out -match [regex]::Escape($ok))) { Die "$script in $login`: not OK (above); nothing after it done" }
}

# a step: a script of PowerShell of a project (its own output shown); it failing stops all
function Run-Ps([string]$dir, [string]$file, [string[]]$a = @()) {
  Say "== $file $($a -join ' ') ($dir)"
  if ($DryRun) { return }
  Push-Location $dir
  try { & powershell -NoProfile -ExecutionPolicy Bypass -File $file @a } finally { Pop-Location }
  if ($LASTEXITCODE) { Die "$file`: exit $LASTEXITCODE; nothing after it done" }
}

# ---------------------------------------------------------------------------------------------------------------
# (with -File, "-Only mm,bank" comes as one string: split at the commas)
$Only = @($Only | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$Force = @($Force | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
# (@(...): an if gives back one element alone, not a list -- and then + joins strings)
$Want = @(if ($Only.Count) { $Only } else { $Projects.Keys })
foreach ($p in @($Want) + @($Force)) { if (-not $Projects.Contains($p)) { Die "unknown: $p (bank, mm, propo, ee)" } }
if (-not $DryRun -and -not $NoStart -and -not (Test-Admin)) { Die 'as an administrator (PowerShell: Run as administrator)' }
if ($Check) { exit (Check-All) }
New-Item -ItemType Directory -Force -Path $State | Out-Null

# 1. git pull: what changed of each since its last update here (else: since before this pull)
Say '== git pull'
$Changed = @{}
$Head = @{}
foreach ($p in $Want) {
  $d = Join-Path $Root $Projects[$p].Dir
  if (-not (Test-Path (Join-Path $d '.git'))) { Say "   ${p}: no $d (left out)"; continue }
  $old = (& git -C $d rev-parse HEAD).Trim()
  $sf = Join-Path $State $p
  if (Test-Path $sf) {
    $s = (Get-Content $sf -Raw).Trim()
    & git -C $d cat-file -e "$s^{commit}" 2>$null
    if ($LASTEXITCODE -eq 0) { $old = $s }
  } elseif (-not $DryRun) { Set-Content -Path $sf -Value $old -Encoding ASCII }   # (a failure below: done again)
  if (-not $DryRun) {
    & git -C $d pull -q --ff-only
    if ($LASTEXITCODE) { Die "${p}: git pull failed (a change of its own there? git -C $d status)" }
  }
  $new = (& git -C $d rev-parse HEAD).Trim()
  $Head[$p] = $new
  $files = @()
  if ($old -ne $new) { $files = @(& git -C $d diff --name-only $old $new) }
  if ($files.Count -or $Force -contains $p) {
    $Changed[$p] = if ($Force -contains $p) { @('*') } else { $files }
    Say ("   ${p}: " + $old.Substring(0, 7) + ' -> ' + $new.Substring(0, 7) + " ($($files.Count) files)" + $(if ($Force -contains $p) { ' (-Force)' } else { '' }))
  } else { Say "   ${p}: as it was" }
  # the bank first: if this very script changed, it runs again, the new one
  if ($p -eq 'bank' -and ($files -contains 'windows/lab_update.ps1') -and -not $DryRun) {
    Say '== lab_update.ps1: a new version, run now'
    $again = @()
    foreach ($k in $PSBoundParameters.Keys) {
      $v = $PSBoundParameters[$k]
      if ($v -is [switch]) { if ($v) { $again += "-$k" } }
      elseif ($v -is [array]) { $again += "-$k"; $again += ($v -join ',') }
      else { $again += "-$k"; $again += "$v" }
    }
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $d 'windows\lab_update.ps1') @again
    exit $LASTEXITCODE
  }
}
function Has([string]$p, [string]$prefix) {
  if (-not $Changed.ContainsKey($p)) { return $false }
  return [bool]($Changed[$p] | Where-Object { $_ -eq '*' -or $_.StartsWith($prefix) })
}
if ($Changed.Count -eq 0) { Say '== nothing changed'; exit (Check-All) }

# 2. the steps of each project that changed
$Sqlplus = $null
if ((Has 'mm' 'db/') -or (Has 'bank' 'db/') -or (Has 'ee' 'db/')) { $Sqlplus = if ($DryRun) { 'sqlplus.exe' } else { Find-SqlPlus }; Say "== SQL*Plus: $Sqlplus" }

if ($Changed.ContainsKey('bank')) {
  $d = Join-Path $Root $Projects['bank'].Dir
  if (Has 'bank' 'db/') {
    $pw = if ($DryRun) { $null } else { Read-Host 'The password of the user BANK (FREEPDB1)' -AsSecureString }
    Run-Sql (Join-Path $d 'db') "bank@$Service" 'INSTALL.sql' '== BANK INSTALL OK' $pw
    $pw = $null
  }
  if (-not $DryRun) { Set-Content -Path (Join-Path $State 'bank') -Value $Head['bank'] -Encoding ASCII }
}

if ($Changed.ContainsKey('mm')) {
  $d = Join-Path $Root $Projects['mm'].Dir
  if (Has 'mm' 'db/') {
    if (-not $NoBackup) { Run-Ps (Join-Path $d 'db') 'backup.ps1' @('-SqlPlus', $Sqlplus) }
    Run-Sql (Join-Path $d 'db') '/@MM_DB' 'INSTALL.sql' '== MM INSTALL OK' $null
  }
  if (Has 'mm' 'api/') { Run-Ps (Join-Path $d 'api') 'install_service.ps1' }
  if ((Has 'mm' 'forms/') -or (Has 'mm' 'db/MM_TEXT.sql')) { Run-Ps (Join-Path $d 'forms') 'build_forms.ps1' }
  if (Has 'mm' 'reports/') { Run-Ps (Join-Path $d 'reports') 'build_reports.ps1' }
  if (-not $DryRun) { Set-Content -Path (Join-Path $State 'mm') -Value $Head['mm'] -Encoding ASCII }
}

if ($Changed.ContainsKey('propo')) {
  $d = Join-Path $Root $Projects['propo'].Dir
  Say "== start-all.bat silent ($d)"
  if (-not $DryRun) {
    Push-Location $d
    try { & cmd /c 'start-all.bat silent' } finally { Pop-Location }
    if ($LASTEXITCODE) { Die "start-all.bat: exit $LASTEXITCODE" }
    Set-Content -Path (Join-Path $State 'propo') -Value $Head['propo'] -Encoding ASCII
  }
}

if ($Changed.ContainsKey('ee')) {
  $d = Join-Path $Root $Projects['ee'].Dir
  if (Has 'ee' 'db/') {
    $pw = if ($DryRun) { $null } else { Read-Host 'The password of the user EE (FREEPDB1)' -AsSecureString }
    Run-Sql (Join-Path $d 'db') "ee@$Service" 'INSTALL.sql' '== EE INSTALL OK' $pw
    $pw = $null
  }
  if (-not $DryRun) { Set-Content -Path (Join-Path $State 'ee') -Value $Head['ee'] -Encoding ASCII }
}

# 3. do they answer
if ($DryRun) { Say '== (dry run: nothing done)'; exit 0 }
exit (Check-All)
