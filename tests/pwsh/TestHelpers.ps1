# TestHelpers.ps1
# Shared setup for delphi-dccbuild Pester tests.
#
# Dot-source this file inside each Describe-level BeforeAll:
#   BeforeAll {
#     . "$PSScriptRoot/TestHelpers.ps1"
#     . (Get-DccBuildScriptPath)
#   }
#
# Provides:
#   Get-ScriptUnderTestPath  - absolute path to delphi-dccbuild.ps1
#   Get-DccBuildScriptPath   - alias of Get-ScriptUnderTestPath
#   Get-DccTestAbsPath       - host-rooted absolute path fixture
#   Get-DccTestRelPath       - host-separated relative path fixture
#   Invoke-ToolProcess       - runs a .ps1 as a child process and returns
#                              [pscustomobject]@{ ExitCode; StdOut; StdErr }
#                              Optional -Shell parameter selects the host
#                              executable (default: 'pwsh').

function Get-ScriptUnderTestPath {
  $path = Join-Path $PSScriptRoot '..\..\source\delphi-dccbuild.ps1'
  return [System.IO.Path]::GetFullPath($path)
}

# Named alias used in delphi-dccbuild.Tests.ps1 for readability.
function Get-DccBuildScriptPath { Get-ScriptUnderTestPath }

# Build an absolute path fixture that is genuinely ROOTED on the running host.
#
#   Get-DccTestAbsPath 'Build' 'bin'  ->  C:\Build\bin  (Windows)
#                                     ->  /Build/bin    (Linux / macOS)
#
# Why this exists: the script under test funnels its path parameters through
# Resolve-DccPath -> [System.IO.Path]::GetFullPath.  A drive-letter literal such
# as 'C:\Build\bin' is NOT rooted on Linux -- GetFullPath treats it as relative
# and prepends the process CWD -- so a hardcoded Windows fixture silently stops
# matching its own expectation on the Linux CI runner.  Note that
# [IO.Path]::Combine('C:\', 'Build', 'bin') does NOT solve this: on Linux it
# yields the still-unrooted string 'C:\/Build/bin'.  The drive letter itself has
# to go.  Use this for every path fixture AND for the expectation it is compared
# against, so both sides are built the same way.
#
# Segments are folded pairwise rather than handed to Combine as one array:
# PowerShell binds a single array argument to Combine's (params string[])
# overload by flattening it into ONE space-joined string, which silently yields
# 'C:\ Projects Sub' instead of 'C:\Projects\Sub'.
function Get-DccTestAbsPath {
  param([Parameter(Position=0, ValueFromRemainingArguments=$true)][string[]]$Segments)
  $path = if ($IsWindows) { 'C:\' } else { '/' }
  foreach ($segment in $Segments) { $path = [System.IO.Path]::Combine($path, $segment) }
  return $path
}

# Build a relative path fixture using the running host's directory separator.
#
#   Get-DccTestRelPath 'out' 'bin'  ->  out\bin  (Windows)
#                                   ->  out/bin  (Linux / macOS)
#
# A literal 'out\bin' is a single legal FILENAME on Linux (backslash is not a
# separator there), so GetFullPath leaves the backslash intact while an
# [IO.Path]::Combine-based expectation uses '/'.  Both the fixture and its
# expectation must come from here.
function Get-DccTestRelPath {
  param([Parameter(Position=0, ValueFromRemainingArguments=$true)][string[]]$Segments)
  $path = ''
  foreach ($segment in $Segments) {
    $path = if ($path) { [System.IO.Path]::Combine($path, $segment) } else { $segment }
  }
  return $path
}

function Invoke-ToolProcess {
  param(
    [Parameter(Mandatory=$true)][string]$ScriptPath,
    [Parameter()][string[]]$Arguments = @(),
    [Parameter()][string]$Shell = 'pwsh',
    [Parameter()][string]$ExecutionPolicy = ''
  )

  $shellArgs = @('-NoProfile', '-NonInteractive')
  if ($ExecutionPolicy) { $shellArgs += @('-ExecutionPolicy', $ExecutionPolicy) }
  $shellArgs += @('-File', $ScriptPath)

  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = $Shell
  foreach ($a in $shellArgs + $Arguments) {
    [void]$psi.ArgumentList.Add($a)
  }
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError  = $true
  $psi.UseShellExecute        = $false

  $p = [System.Diagnostics.Process]::new()
  $p.StartInfo = $psi
  [void]$p.Start()

  $stdoutTask = $p.StandardOutput.ReadToEndAsync()
  $stderrTask = $p.StandardError.ReadToEndAsync()
  $p.WaitForExit()
  $stdout = $stdoutTask.GetAwaiter().GetResult()
  $stderr = $stderrTask.GetAwaiter().GetResult()

  [pscustomobject]@{
    ExitCode = $p.ExitCode
    StdOut   = ($stdout -split '\r?\n' | Where-Object { $_ -ne '' })
    StdErr   = ($stderr -split '\r?\n' | Where-Object { $_ -ne '' })
  }
}
