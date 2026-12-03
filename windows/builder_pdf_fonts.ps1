# builder_pdf_fonts.ps1 -- on the Windows PC of Report Builder: its PDF (File > Generate to File > PDF) with the
# TrueType "Courier New" of Windows (cour.ttf, Greek), not a font of 10 letters a inch. Without it the Builder
# had no PDF font for "Courier New" (BK_VOUCHER: Courier New 7) and drew it wide: REP-1814 "cannot fit" in field
# after field (F_RUN_SUMS, F_AITIOL, ...) and no Greek.
# As reports_server.ps1 of PROPO (retro/oracle/windows), for the Builder alone:
#   1. each uifont.ali of the Builder (the domain, ReportsToolsComponent; the Oracle_Home: guicommon\tk\admin
#      and tools\common, where the engine reads it): [ PDF:Subset ] "Courier New" and Courier -> cour.ttf, their
#      bold -> courbd.ttf (the bold first); an alias of these faces in [ Global ] put in a comment (else the subset
#      is skipped). Each file kept first (.<date>.bak);
#   2. REPORTS_PATH of the user with the folder of the fonts of Windows (the engine looks for the .ttf there), and
#      REPORTS_ENHANCED_SUBSET=YES.
# Then close Report Builder and open it again. Run again: it changes nothing twice. ASCII on purpose (Windows
# PowerShell 5 reads it as ANSI).
#   powershell -ExecutionPolicy Bypass -File builder_pdf_fonts.ps1 [-OracleHome ...] [-Domain ...] [-Check]
param(
  [string]$OracleHome = 'C:\Oracle\Middleware\Oracle_Home',
  [string]$Domain = '',
  [switch]$Check
)
$ErrorActionPreference = 'Stop'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$fonts = Join-Path $env:SystemRoot 'Fonts'
if (-not $Domain) { $Domain = if ($env:DOMAIN_HOME) { $env:DOMAIN_HOME } else { "$OracleHome\user_projects\domains\forms_domain" } }
if (-not (Test-Path $OracleHome)) { throw "no $OracleHome (-OracleHome <the Oracle_Home of Report Builder>)" }
foreach ($f in 'cour.ttf', 'courbd.ttf') { if (-not (Test-Path "$fonts\$f")) { throw "no $fonts\$f" } }

# the uifont.ali of the Builder
$alis = @()
foreach ($d in "$OracleHome\guicommon\tk\admin", "$OracleHome\tools\common") {
  if (Test-Path "$d\uifont.ali") { $alis += "$d\uifont.ali" }
}
if (Test-Path "$Domain\config\fmwconfig\components\ReportsToolsComponent") {
  $alis += @(Get-ChildItem "$Domain\config\fmwconfig\components\ReportsToolsComponent" -Recurse -Filter uifont.ali |
             ForEach-Object { $_.FullName })
}
if (-not $alis) { throw "no uifont.ali in $OracleHome nor in $Domain (-OracleHome, -Domain)" }

# (the bold before the face itself: the most particular first, as the example of Oracle in the file)
$subset = [ordered]@{ '"Courier New"...Bold' = 'courbd.ttf'; '"Courier New"' = 'cour.ttf';
                      'Courier...Bold' = 'courbd.ttf'; 'Courier' = 'cour.ttf' }
$fontRe = '^\s*("Courier New"|Courier)(?=\s*=)'
foreach ($ali in $alis) {
  $a = @(Get-Content $ali)
  $out = New-Object System.Collections.Generic.List[string]
  $section = ''
  $have = @{}
  foreach ($l in $a) {
    if ($l -match '^\s*\[\s*([^\]]+?)\s*\]') { $section = $Matches[1] }
    if ($section -eq 'Global' -and $l -match $fontRe) {
      $out.Add("# (builder_pdf_fonts.ps1: no alias, for the PDF subset) $l")
      continue
    }
    if ($section -eq 'PDF:Subset' -and $l -match '^\s*("[^"]+"[^\s=]*|[^\s=#]+)\s*=') { $have[$Matches[1]] = $true }
    $out.Add($l)
  }
  $missing = @($subset.Keys | Where-Object { -not $have.ContainsKey($_) })
  if ($missing.Count) {
    $at = -1
    for ($k = 0; $k -lt $out.Count; $k++) { if ($out[$k] -match '^\s*\[\s*PDF:Subset\s*\]') { $at = $k } }
    if ($at -lt 0) { $out.Add(''); $out.Add('[ PDF:Subset ]'); $at = $out.Count - 1 }
    $add = foreach ($m in $missing) { '{0} = "{1}"' -f $m, $subset[$m] }
    $out.InsertRange($at + 1, [string[]]@($add))
  }
  if (($out -join "`n") -eq ($a -join "`n")) {
    Write-Host "== ${ali}: as it should be already"
  } elseif ($Check) {
    Write-Host "== ${ali}: NOT yet (missing in [ PDF:Subset ]: $($missing -join ', '))"
  } else {
    Copy-Item $ali "$ali.$stamp.bak"
    Set-Content $ali -Encoding ASCII -Value $out
    Write-Host "== ${ali}: [ PDF:Subset ] Courier New, Courier -> cour.ttf / courbd.ttf (kept: $ali.$stamp.bak)"
  }
}

# REPORTS_PATH of the user: the fonts of Windows in it
$rp = [Environment]::GetEnvironmentVariable('REPORTS_PATH', 'User')
$parts = @(if ($rp) { $rp -split ';' | Where-Object { $_ } })
if ($parts | Where-Object { $_.TrimEnd('\') -ieq $fonts }) {
  Write-Host "== REPORTS_PATH of the user has $fonts already"
} elseif ($Check) {
  Write-Host "== REPORTS_PATH of the user: NOT yet $fonts"
} else {
  [Environment]::SetEnvironmentVariable('REPORTS_PATH', (($parts + $fonts) -join ';'), 'User')
  Write-Host "== REPORTS_PATH of the user: + $fonts"
}
if (-not $Check) { [Environment]::SetEnvironmentVariable('REPORTS_ENHANCED_SUBSET', 'YES', 'User') }
Write-Host '== now: close Report Builder, open it again, File > Generate to File > PDF'
Write-Host '== right: in the PDF, File > Properties > Fonts: CourierNew (Embedded Subset)'
