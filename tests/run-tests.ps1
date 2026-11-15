# tests/run-tests.ps1
if ($PSVersionTable.PSVersion.Major -lt 7) {
  Write-Error "Tests require PowerShell 7+."
  exit 1
}
if ($IsWindows) {
  Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process
}
# Pinned to the 5.x line: this suite targets Pester 5.7+ (see PesterConfig.psd1
# and the #Requires in each test file).  Without the upper bound a box that also
# has Pester 6 installed imports 6.x and diverges from CI.
Import-Module Pester -MinimumVersion 5.7.0 -MaximumVersion 5.99.99 -Force
Push-Location (Join-Path $PSScriptRoot '..')
$config = New-PesterConfiguration -Hashtable (Import-PowerShellDataFile "$PSScriptRoot/pwsh/PesterConfig.psd1")
$config.Run.PassThru = $true
$result = $null
try {
  $result = Invoke-Pester -Configuration $config
} finally {
  Pop-Location
}
if ($result.FailedCount -gt 0) { exit 1 }
