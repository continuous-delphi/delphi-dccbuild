#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.7.0' }
<#
.SYNOPSIS
  Tests for delphi-dccbuild.ps1

.DESCRIPTION
  Covers the pure helper functions and mockable build flow.
  No tests invoke DCC or any external compiler.

  Describe 1 - Resolve-RootDir:
    Explicit -RootDir takes precedence over pipeline object.
    Pipeline .rootDir used when no explicit param.
    Returns null when neither source provides a value.
    Returns null when pipeline object has null/empty/absent rootDir.

  Describe 2 - Get-CompilerName:
    Returns correct DCC base name for each platform family.

  Describe 3 - Get-CompilerBinFolders (issue #23):
    64-bit compiler names (plus dccarm64ec) return bin64 THEN bin, in that
    preference order; every other name returns bin alone.

  Describe 4 - Get-CompilerPathCandidates:
    Win32 / Android32 offer one candidate under bin.
    Win64 / WinARM64EC / Android64 offer bin64 first, then bin.

  Describe 4a - Get-CompilerPath (filesystem probe, issues #23 and #24):
    Both present (12 Athens, 13 Florence): Win64 resolves bin64, Win32 bin.
    Only bin present (XE2 .. 11 Alexandria): Win64 and the other 64-bit
    targets (macOS64, Linux64, Android64, iOS64) fall back to bin.
    Only bin64 present: Win64 resolves there; Win32 is null (never probed there).
    Neither present: null -- including when a directory sits at the exe path.
    The .cfg decides between two copies (#24): the pair in bin64 keeps bin64;
    the exe in bin64 with the pair in bin resolves bin; no .cfg anywhere falls
    back to the bin64 exe; a .cfg with no exe beside it is ignored; and
    Get-CompilerPath takes no NoConfig parameter, by design.

  Describe 4b - Get-CompilerConfigPath (issue #24):
    Names <compiler>.cfg in the SAME directory as the executable.

  Describe 5 - Get-RsvarsPath:
    Derives bin\rsvars.bat path from rootDir.

  Describe 6 - Invoke-RsvarsEnvironment:
    Applies KEY=VALUE lines to process environment.
    Throws when Get-RsvarsEnvLines returns zero parseable lines.
    Propagates throw from Get-RsvarsEnvLines.

  Describe 7 - Invoke-DccProject:
    Passes ProjectFile as first argument to Invoke-DccExe.
    Passes -B flag when Target is Rebuild.
    Does not pass -B flag when Target is Build.
    Passes uppercased -D<Config> define.
    Passes -Q when Verbosity is quiet.
    Does not pass -Q when Verbosity is normal.
    Forwards -ShowOutput switch to Invoke-DccExe.
    Returns the result object from Invoke-DccExe.
    ExeOutputDir adds -E flag; omitted adds nothing.
    DcuOutputDir adds -N0 flag.
    UnitSearchPath single entry adds -U flag; multiple joined with semicolons.
    IncludePath single entry adds -I flag; multiple joined with semicolons.
    Namespace single entry adds a -NS flag with that value.
    Namespace multiple entries are joined with semicolons into a single -NS flag.
    Namespace omitted adds no -NS argument.
    Define omitted adds no extra -D argument beyond the config define.
    Define single entry adds a -D flag with that value.
    Define multiple entries are joined with semicolons into a single -D flag.
    NoConfig switch adds --no-config; omitted adds nothing.
    ResourcePath single/multiple adds -R (semicolon-joined); omitted adds nothing.
    BplOutputDir/DcpOutputDir/BpiOutputDir add -LE/-LN/-NB; omitted add nothing.
    LinkPackage single/multiple adds -LU (semicolon-joined); omitted adds nothing (static default).
    Linker adds --linker with the resolved path; omitted adds nothing.
    LibraryPath single/multiple adds ONE --libpath (semicolon-joined); omitted adds nothing.
    LinkerOption emits one --linker-option per entry, verbatim, in order; omitted adds nothing.
    AllowUndefined adds --allow-undefined; TargetTriple adds --target; omitted add nothing.
    ExtraArgs appended verbatim after modeled switches; boundaries/order preserved; omitted adds nothing.
    ExtraArgs still come after the linker switches.

  Describe 8 - Main flow (via Invoke-ToolProcess, no DCC calls):
    Exits 3 when no rootDir is provided (no pipeline, no -RootDir).
    Exits 3 when rootDir directory does not exist on disk.
    Exits 3 when rootDir exists but rsvars.bat is absent.
    Exits 3 when rsvars.bat exists but compiler exe is absent.
    Exits 3 naming BOTH probed paths when a 64-bit compiler is in neither.
    Exits 4 (not 3) for Win64 when dcc64.exe lives only in bin\ -- issue #23.
    Exits 4 when rsvars.bat and compiler exist but project file does not.
    A compiler with no .cfg beside it is not fatal, and emits no warning line
      (which would land on stdout and corrupt -Format json) -- issue #24.
    -SkipRsvars bypasses the rsvars.bat requirement (exit 4, not 3; no rsvars in stderr).
    -SkipRsvars still requires the compiler exe (exit 3 citing dcc32).

  Describe 9 - Resolve-WorkingDirectory:
    Defaults to the resolved project file's folder when WorkingDirectory empty/whitespace.
    Returns an explicit absolute WorkingDirectory unchanged.
    Resolves an explicit relative WorkingDirectory to absolute against the process CWD.

  Describe 10 - Resolve-DccPath / Resolve-DccPaths:
    Empty/whitespace passes through; absolute unchanged; relative resolved against process CWD.
    Empty array -> empty array; multi-entry array resolves each entry.

  Describe 11 - Invoke-DccProject working directory and relative-path anchoring:
    WorkingDirectory is forwarded to Invoke-DccExe.
    Relative -ExeOutputDir anchors to the caller CWD, not the project dir.
    Relative -Linker / -LibraryPath anchor to the caller CWD, not the project dir.
    -LinkerOption / -TargetTriple pass through untouched (never path-resolved).

  Describe 12 - Invoke-DccExe working directory (invokes cmd.exe to observe child CWD):
    Child process runs in the requested working directory; [Environment]::CurrentDirectory restored.
    Working directory restored even when the child exits non-zero.
    Omitting WorkingDirectory leaves the process CWD untouched.

  Describe 13 - Write-DccResult (-OutputFile / -Format):
    Omitting both emits the PSCustomObject to the pipeline (default, unchanged).
    -Format json emits a single compressed JSON line to the pipeline.
    -Format json round-trips to an object whose fields match the source.
    -OutputFile writes the result as compressed JSON to the given path.
    -OutputFile is written even when -Format object is used (default).
    -OutputFile JSON round-trips to an object whose fields match the source.

  Describe 14 - Get-DccBuildCount (warnings/errors parity with delphi-msbuild,
  plus the hint count msbuild has no counterpart for -- issue #21):
    Null / empty / whitespace / clean output yields 0 / 0 / 0 (no StrictMode throw).
    Each W#### line counts as a warning; each E#### line counts as an error.
    F#### (fatal) is folded into the error count; E#### + F#### tally together.
    Each H#### line counts as a hint, and as NEITHER a warning nor an error.
    The word-boundary heuristic is held to its documented direction: an H code
    quoted inside another diagnostic's text is counted (fails clean, never
    passes dirty), and the three patterns do not poach each other's codes.
    A realistic mixed build log is counted correctly; counts are integers.
    The emitted result object publishes the hint count -- asserted against the
    script's source text, since the exec block that builds the object cannot run
    in this suite (no compiler, and the dot-source guard skips it by design).

  Describe 15 - Invoke-DccExe output capture (tee):
    Output is captured (not null) under -ShowOutput, so Get-DccBuildCount still counts.
    Output is captured without -ShowOutput as well.
    Lines stream to the information stream only when -ShowOutput is set.
#>

Describe 'Resolve-RootDir' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'returns explicit RootDir when provided' {
    $result = Resolve-RootDir -ExplicitRootDir 'C:\Explicit\Root' -Installation $null
    $result | Should -Be 'C:\Explicit\Root'
  }

  It 'explicit RootDir takes precedence over pipeline .rootDir' {
    $inst = [pscustomobject]@{ rootDir = 'C:\From\Pipeline' }
    $result = Resolve-RootDir -ExplicitRootDir 'C:\Explicit\Root' -Installation $inst
    $result | Should -Be 'C:\Explicit\Root'
  }

  It 'returns pipeline .rootDir when no explicit param' {
    $inst = [pscustomobject]@{ rootDir = 'C:\From\Pipeline' }
    $result = Resolve-RootDir -ExplicitRootDir '' -Installation $inst
    $result | Should -Be 'C:\From\Pipeline'
  }

  It 'returns null when neither source provides a value' {
    $result = Resolve-RootDir -ExplicitRootDir '' -Installation $null
    $result | Should -BeNull
  }

  It 'returns null when pipeline object has null rootDir' {
    $inst = [pscustomobject]@{ rootDir = $null }
    $result = Resolve-RootDir -ExplicitRootDir '' -Installation $inst
    $result | Should -BeNull
  }

  It 'returns null when pipeline object has empty rootDir' {
    $inst = [pscustomobject]@{ rootDir = '   ' }
    $result = Resolve-RootDir -ExplicitRootDir '' -Installation $inst
    $result | Should -BeNull
  }

  It 'returns null when pipeline object has no rootDir property' {
    $inst = [pscustomobject]@{ verDefine = 'VER360' }
    $result = Resolve-RootDir -ExplicitRootDir '' -Installation $inst
    $result | Should -BeNull
  }

}

Describe 'Get-CompilerName' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'returns dcc32 for Win32' {
    Get-CompilerName -Platform 'Win32' | Should -Be 'dcc32'
  }

  It 'returns dcc64 for Win64' {
    Get-CompilerName -Platform 'Win64' | Should -Be 'dcc64'
  }

  It 'returns dccarm64ec for WinARM64EC' {
    Get-CompilerName -Platform 'WinARM64EC' | Should -Be 'dccarm64ec'
  }

  It 'returns dccosx for macOS32' {
    Get-CompilerName -Platform 'macOS32' | Should -Be 'dccosx'
  }

  It 'returns dccosx64 for macOS64' {
    Get-CompilerName -Platform 'macOS64' | Should -Be 'dccosx64'
  }

  It 'returns dccosxarm64 for macOSARM64' {
    Get-CompilerName -Platform 'macOSARM64' | Should -Be 'dccosxarm64'
  }

  It 'returns dcclinux64 for Linux64' {
    Get-CompilerName -Platform 'Linux64' | Should -Be 'dcclinux64'
  }

  It 'returns dccaarm for Android32' {
    Get-CompilerName -Platform 'Android32' | Should -Be 'dccaarm'
  }

  It 'returns dccaarm64 for Android64' {
    Get-CompilerName -Platform 'Android64' | Should -Be 'dccaarm64'
  }

}

Describe 'Get-CompilerBinFolders' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'returns bin only for dcc32' {
    @(Get-CompilerBinFolders -CompilerName 'dcc32') | Should -Be @('bin')
  }

  It 'returns bin64 then bin for dcc64' {
    @(Get-CompilerBinFolders -CompilerName 'dcc64') | Should -Be @('bin64', 'bin')
  }

  It 'returns bin64 then bin for dccarm64ec' {
    @(Get-CompilerBinFolders -CompilerName 'dccarm64ec') | Should -Be @('bin64', 'bin')
  }

  It 'returns bin only for dccosx (macOS32)' {
    @(Get-CompilerBinFolders -CompilerName 'dccosx') | Should -Be @('bin')
  }

  It 'returns bin64 then bin for dccosx64 (macOS64)' {
    @(Get-CompilerBinFolders -CompilerName 'dccosx64') | Should -Be @('bin64', 'bin')
  }

  It 'returns bin64 then bin for dccosxarm64 (macOSARM64)' {
    @(Get-CompilerBinFolders -CompilerName 'dccosxarm64') | Should -Be @('bin64', 'bin')
  }

  It 'returns bin64 then bin for dcclinux64' {
    @(Get-CompilerBinFolders -CompilerName 'dcclinux64') | Should -Be @('bin64', 'bin')
  }

  It 'returns bin only for dccaarm (Android32)' {
    @(Get-CompilerBinFolders -CompilerName 'dccaarm') | Should -Be @('bin')
  }

  It 'returns bin64 then bin for dccaarm64 (Android64)' {
    @(Get-CompilerBinFolders -CompilerName 'dccaarm64') | Should -Be @('bin64', 'bin')
  }

  It 'lists bin64 before bin, so the 64-bit hosted build wins when both exist' {
    @(Get-CompilerBinFolders -CompilerName 'dcc64')[0] | Should -Be 'bin64'
  }

}

Describe 'Get-CompilerPathCandidates' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'offers only bin/dcc32.exe for Win32' {
    $root   = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'fake-delphi', '23.0')
    $result = @(Get-CompilerPathCandidates -RootDir $root -Platform 'Win32')
    $result | Should -Be @([System.IO.Path]::Combine($root, 'bin', 'dcc32.exe'))
  }

  It 'offers bin64/dcc64.exe then bin/dcc64.exe for Win64' {
    $root   = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'fake-delphi', '23.0')
    $result = @(Get-CompilerPathCandidates -RootDir $root -Platform 'Win64')
    $result | Should -Be @(
      [System.IO.Path]::Combine($root, 'bin64', 'dcc64.exe'),
      [System.IO.Path]::Combine($root, 'bin', 'dcc64.exe')
    )
  }

  It 'offers both locations for WinARM64EC' {
    $root   = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'fake-delphi', '23.0')
    $result = @(Get-CompilerPathCandidates -RootDir $root -Platform 'WinARM64EC')
    $result | Should -Be @(
      [System.IO.Path]::Combine($root, 'bin64', 'dccarm64ec.exe'),
      [System.IO.Path]::Combine($root, 'bin', 'dccarm64ec.exe')
    )
  }

  It 'offers only bin/dccaarm.exe for Android32' {
    $root   = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'fake-delphi', '23.0')
    $result = @(Get-CompilerPathCandidates -RootDir $root -Platform 'Android32')
    $result | Should -Be @([System.IO.Path]::Combine($root, 'bin', 'dccaarm.exe'))
  }

  It 'offers both locations for Android64' {
    $root   = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'fake-delphi', '23.0')
    $result = @(Get-CompilerPathCandidates -RootDir $root -Platform 'Android64')
    $result | Should -Be @(
      [System.IO.Path]::Combine($root, 'bin64', 'dccaarm64.exe'),
      [System.IO.Path]::Combine($root, 'bin', 'dccaarm64.exe')
    )
  }

}

Describe 'Get-CompilerPath (filesystem probe)' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)

    # Seed a fake toolchain tree.  A compiler "exists" iff its file is present,
    # so each layout below models one real-world shape:
    #   both    -- 12 Athens / 13 Florence: bin\ AND bin64\ carry dcc64.exe
    #   binOnly -- XE2 .. 11 Alexandria: every compiler lives in bin\
    #   bin64Only / neither -- degenerate trees, asserted for completeness
    function New-FakeToolchain {
      param([string]$Name, [string[]]$Files)
      $root = Join-Path $TestDrive $Name
      foreach ($file in $Files) {
        $null = New-Item -ItemType File -Path (Join-Path $root $file) -Force
      }
      $null = New-Item -ItemType Directory -Path $root -Force
      return $root
    }

    $script:rootBoth = New-FakeToolchain -Name 'both' -Files @(
      (Join-Path 'bin'   'dcc32.exe'),
      (Join-Path 'bin'   'dcc64.exe'),
      (Join-Path 'bin64' 'dcc32.exe'),
      (Join-Path 'bin64' 'dcc64.exe')
    )

    $script:rootBinOnly = New-FakeToolchain -Name 'binOnly' -Files @(
      (Join-Path 'bin' 'dcc32.exe'),
      (Join-Path 'bin' 'dcc64.exe'),
      (Join-Path 'bin' 'dccosx64.exe'),
      (Join-Path 'bin' 'dcclinux64.exe'),
      (Join-Path 'bin' 'dccaarm64.exe'),
      (Join-Path 'bin' 'dcciosarm64.exe')
    )

    $script:rootBin64Only = New-FakeToolchain -Name 'bin64Only' -Files @(
      (Join-Path 'bin64' 'dcc64.exe')
    )

    $script:rootNeither = New-FakeToolchain -Name 'neither' -Files @()
  }

  Context 'both bin and bin64 carry the compiler (12 Athens, 13 Florence)' {

    It 'prefers the 64-bit hosted bin64\dcc64.exe for Win64' {
      Get-CompilerPath -RootDir $script:rootBoth -Platform 'Win64' |
        Should -Be ([System.IO.Path]::Combine($script:rootBoth, 'bin64', 'dcc64.exe'))
    }

    It 'still resolves Win32 from bin, not the bin64 copy of dcc32.exe' {
      Get-CompilerPath -RootDir $script:rootBoth -Platform 'Win32' |
        Should -Be ([System.IO.Path]::Combine($script:rootBoth, 'bin', 'dcc32.exe'))
    }

  }

  Context 'only bin carries the compiler (XE2 .. 11 Alexandria)' {

    It 'falls back to bin\dcc64.exe for Win64' {
      Get-CompilerPath -RootDir $script:rootBinOnly -Platform 'Win64' |
        Should -Be ([System.IO.Path]::Combine($script:rootBinOnly, 'bin', 'dcc64.exe'))
    }

    It 'resolves Win32 from bin' {
      Get-CompilerPath -RootDir $script:rootBinOnly -Platform 'Win32' |
        Should -Be ([System.IO.Path]::Combine($script:rootBinOnly, 'bin', 'dcc32.exe'))
    }

    It 'falls back to bin for <Platform> (<Compiler>)' -ForEach @(
      @{ Platform = 'macOS64';  Compiler = 'dccosx64.exe' }
      @{ Platform = 'Linux64';  Compiler = 'dcclinux64.exe' }
      @{ Platform = 'Android64'; Compiler = 'dccaarm64.exe' }
      @{ Platform = 'iOS64';    Compiler = 'dcciosarm64.exe' }
    ) {
      Get-CompilerPath -RootDir $script:rootBinOnly -Platform $Platform |
        Should -Be ([System.IO.Path]::Combine($script:rootBinOnly, 'bin', $Compiler))
    }

  }

  Context 'only bin64 carries the compiler' {

    It 'resolves Win64 from bin64' {
      Get-CompilerPath -RootDir $script:rootBin64Only -Platform 'Win64' |
        Should -Be ([System.IO.Path]::Combine($script:rootBin64Only, 'bin64', 'dcc64.exe'))
    }

    It 'returns null for Win32, which is never searched for in bin64' {
      Get-CompilerPath -RootDir $script:rootBin64Only -Platform 'Win32' | Should -BeNull
    }

  }

  Context 'neither location carries the compiler' {

    It 'returns null for Win64' {
      Get-CompilerPath -RootDir $script:rootNeither -Platform 'Win64' | Should -BeNull
    }

    It 'returns null for Win32' {
      Get-CompilerPath -RootDir $script:rootNeither -Platform 'Win32' | Should -BeNull
    }

    It 'returns null when a directory, not a file, sits at the compiler path' {
      $root = Join-Path $TestDrive 'dirInTheWay'
      $null = New-Item -ItemType Directory -Path (Join-Path (Join-Path $root 'bin64') 'dcc64.exe') -Force
      Get-CompilerPath -RootDir $root -Platform 'Win64' | Should -BeNull
    }

  }

  Context 'the .cfg decides between two copies of the compiler (issue #24)' {

    # DCC reads <name>.cfg from the directory holding the executable it runs, so
    # a .cfg beside the OTHER copy is never consulted. Probing for the exe alone
    # therefore picked bin64\dcclinux64.exe on the installed 13 Florence, where
    # only bin\ holds the pair, and the build died with F1027 Unit not found.
    #
    # The layouts below are the four the ticket asks for, plus the degenerate
    # cfg-without-exe cases. None of them needs a real toolchain.

    BeforeAll {
      $script:rootPairInBin64 = New-FakeToolchain -Name 'cfg-pair-bin64' -Files @(
        (Join-Path 'bin'   'dcc64.exe'),
        (Join-Path 'bin'   'dcc64.cfg'),
        (Join-Path 'bin64' 'dcc64.exe'),
        (Join-Path 'bin64' 'dcc64.cfg')
      )

      # 13 Florence dcclinux64: the exe in both, the .cfg only in bin.
      $script:rootPairInBinOnly = New-FakeToolchain -Name 'cfg-pair-bin' -Files @(
        (Join-Path 'bin'   'dcclinux64.exe'),
        (Join-Path 'bin'   'dcclinux64.cfg'),
        (Join-Path 'bin64' 'dcclinux64.exe')
      )

      # The trimmed portable 12 Athens shape: an exe and no .cfg anywhere.
      $script:rootNoCfgAnywhere = New-FakeToolchain -Name 'cfg-none' -Files @(
        (Join-Path 'bin64' 'dcc64.exe'),
        (Join-Path 'bin'   'dcc64.exe')
      )

      # A .cfg with no exe beside it must not be mistaken for a usable pair.
      $script:rootCfgWithoutExe = New-FakeToolchain -Name 'cfg-orphan' -Files @(
        (Join-Path 'bin64' 'dcc64.cfg'),
        (Join-Path 'bin'   'dcc64.exe'),
        (Join-Path 'bin'   'dcc64.cfg')
      )
    }

    It 'keeps bin64 when the pair is there (12 Athens, 13 Florence Win64)' {
      Get-CompilerPath -RootDir $script:rootPairInBin64 -Platform 'Win64' |
        Should -Be ([System.IO.Path]::Combine($script:rootPairInBin64, 'bin64', 'dcc64.exe'))
    }

    It 'prefers bin when only bin has the .cfg, over the bin64 exe alone' {
      Get-CompilerPath -RootDir $script:rootPairInBinOnly -Platform 'Linux64' |
        Should -Be ([System.IO.Path]::Combine($script:rootPairInBinOnly, 'bin', 'dcclinux64.exe'))
    }

    It 'still resolves bin64 when no candidate has a .cfg at all' {
      # The exe-only fallback. A missing .cfg must never be fatal: -NoConfig
      # builds without one, and trimmed toolchains ship without one.
      Get-CompilerPath -RootDir $script:rootNoCfgAnywhere -Platform 'Win64' |
        Should -Be ([System.IO.Path]::Combine($script:rootNoCfgAnywhere, 'bin64', 'dcc64.exe'))
    }

    It 'ignores a .cfg that has no executable beside it' {
      Get-CompilerPath -RootDir $script:rootCfgWithoutExe -Platform 'Win64' |
        Should -Be ([System.IO.Path]::Combine($script:rootCfgWithoutExe, 'bin', 'dcc64.exe'))
    }

    It 'returns null when the .cfg is the only thing present' {
      $root = New-FakeToolchain -Name 'cfg-only' -Files @((Join-Path 'bin64' 'dcc64.cfg'))
      Get-CompilerPath -RootDir $root -Platform 'Win64' | Should -BeNull
    }

    It 'takes no NoConfig parameter -- that suppresses READING the cfg, not choosing the binary' {
      # The resolved path must be one function of the filesystem for every
      # caller, including delphi-inspect, which reports the same folder from the
      # same rule. A -NoConfig-aware resolution would make the two disagree again.
      (Get-Command Get-CompilerPath).Parameters.Keys | Should -Not -Contain 'NoConfig'
    }

  }

}

Describe 'Get-CompilerConfigPath' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'names <Cfg> beside <Exe>' -ForEach @(
    @{ Exe = 'dcc64.exe';      Cfg = 'dcc64.cfg' }
    @{ Exe = 'dcclinux64.exe'; Cfg = 'dcclinux64.cfg' }
    @{ Exe = 'dccarm64ec.exe'; Cfg = 'dccarm64ec.cfg' }
  ) {
    $dir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'fake-delphi', 'bin64')
    Get-CompilerConfigPath -CompilerPath (Join-Path $dir $Exe) | Should -Be (Join-Path $dir $Cfg)
  }

  It 'keeps the .cfg in the SAME directory as the executable' {
    # The whole point: DCC reads the config next to the binary it runs, so this
    # must never reach across to the other bin folder.  The fixture is built
    # host-rooted because the assertion splits it back apart: a 'C:\...' literal
    # holds no separator on Linux, so Split-Path -Parent returns '' there.
    $dir  = Get-DccTestAbsPath 'Delphi' 'RADStudio37' 'bin64'
    $path = Get-CompilerConfigPath -CompilerPath (Join-Path $dir 'dcclinux64.exe')
    Split-Path -Parent $path | Should -Be $dir
  }

}

Describe 'Get-RsvarsPath' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'produces the rsvars.bat path under the bin subdirectory' {
    $root   = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'fake-delphi', '23.0')
    $result = Get-RsvarsPath -RootDir $root
    $result | Should -Be ([System.IO.Path]::Combine($root, 'bin', 'rsvars.bat'))
  }

  It 'handles trailing separator in rootDir' {
    $root   = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'fake-delphi', '23.0')
    $sep    = [System.IO.Path]::DirectorySeparatorChar
    $result = Get-RsvarsPath -RootDir "${root}${sep}"
    $result | Should -Be ([System.IO.Path]::Combine($root, 'bin', 'rsvars.bat'))
  }

}

Describe 'Invoke-RsvarsEnvironment' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  Context 'applies environment variables from Get-RsvarsEnvLines output' {

    BeforeAll {
      Mock Get-RsvarsEnvLines {
        return @(
          'BDS=C:\RAD\Studio\23.0',
          'BDSCOMMONDIR=C:\Users\Public\Documents\Embarcadero\Studio\23.0'
        )
      }
      Invoke-RsvarsEnvironment -RsvarsPath 'C:\RAD\Studio\23.0\bin\rsvars.bat'
    }

    It 'sets BDS in process environment' {
      [Environment]::GetEnvironmentVariable('BDS', 'Process') | Should -Be 'C:\RAD\Studio\23.0'
    }

    It 'sets BDSCOMMONDIR in process environment' {
      [Environment]::GetEnvironmentVariable('BDSCOMMONDIR', 'Process') |
        Should -Be 'C:\Users\Public\Documents\Embarcadero\Studio\23.0'
    }

    It 'calls Get-RsvarsEnvLines with the rsvars path' {
      Mock Get-RsvarsEnvLines { return @('BDS=C:\RAD\Studio\23.0') }
      Invoke-RsvarsEnvironment -RsvarsPath 'C:\RAD\Studio\23.0\bin\rsvars.bat'
      Should -Invoke Get-RsvarsEnvLines -ParameterFilter {
        $RsvarsPath -eq 'C:\RAD\Studio\23.0\bin\rsvars.bat'
      } -Times 1 -Exactly
    }

  }

  Context 'throws when Get-RsvarsEnvLines returns no parseable lines' {

    BeforeAll {
      Mock Get-RsvarsEnvLines { return @() }
    }

    It 'throws with a descriptive message' {
      { Invoke-RsvarsEnvironment -RsvarsPath 'C:\fake\rsvars.bat' } |
        Should -Throw -ExpectedMessage '*no environment variables*'
    }

  }

  Context 'propagates throw from Get-RsvarsEnvLines' {

    BeforeAll {
      Mock Get-RsvarsEnvLines { throw 'rsvars.bat exited with code 1 : C:\bad\rsvars.bat' }
    }

    It 'throws the error from Get-RsvarsEnvLines' {
      { Invoke-RsvarsEnvironment -RsvarsPath 'C:\bad\rsvars.bat' } |
        Should -Throw -ExpectedMessage '*rsvars.bat exited with code 1*'
    }

  }

}

Describe 'Invoke-DccProject' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  Context 'Build target with Debug config, normal verbosity' {

    BeforeAll {
      $script:capturedCompilerPath = $null
      $script:capturedArgs         = $null
      $script:capturedShowOutput   = $false
      Mock Invoke-DccExe {
        $script:capturedCompilerPath = $CompilerPath
        $script:capturedArgs         = $Arguments
        $script:capturedShowOutput   = [bool]$ShowOutput
        return [pscustomobject]@{ ExitCode = 0; Output = 'ok' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'passes ProjectFile as first argument' {
      $script:capturedArgs[0] | Should -Be 'C:\Projects\MyApp.dpr'
    }

    It 'passes -DDEBUG define' {
      $script:capturedArgs | Should -Contain '-DDEBUG'
    }

    It 'does not pass -B for Build target' {
      $script:capturedArgs | Should -Not -Contain '-B'
    }

    It 'does not pass -Q for normal verbosity' {
      $script:capturedArgs | Should -Not -Contain '-Q'
    }

    It 'passes the compiler path to Invoke-DccExe' {
      $script:capturedCompilerPath | Should -Be 'C:\RAD\Studio\23.0\bin\dcc32.exe'
    }

  }

  Context 'Rebuild target' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Rebuild' `
        -Verbosity    'normal'
    }

    It 'passes -B for Rebuild target' {
      $script:capturedArgs | Should -Contain '-B'
    }

  }

  Context 'Release config' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Release' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'passes -DRELEASE define' {
      $script:capturedArgs | Should -Contain '-DRELEASE'
    }

    It 'does not pass -DDEBUG define' {
      $script:capturedArgs | Should -Not -Contain '-DDEBUG'
    }

  }

  Context 'lowercase config is uppercased in define' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'release' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'define is uppercased to -DRELEASE' {
      $script:capturedArgs | Should -Contain '-DRELEASE'
    }

  }

  Context 'quiet verbosity' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'quiet'
    }

    It 'passes -Q for quiet verbosity' {
      $script:capturedArgs | Should -Contain '-Q'
    }

  }

  Context 'ShowOutput switch is forwarded' {

    BeforeAll {
      $script:capturedShowOutput = $false
      Mock Invoke-DccExe {
        $script:capturedShowOutput = [bool]$ShowOutput
        return [pscustomobject]@{ ExitCode = 0; Output = $null }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -ShowOutput
    }

    It 'passes ShowOutput=$true to Invoke-DccExe' {
      $script:capturedShowOutput | Should -Be $true
    }

  }

  Context 'returns the result object from Invoke-DccExe' {

    BeforeAll {
      Mock Invoke-DccExe {
        return [pscustomobject]@{ ExitCode = 7; Output = 'compiler error text' }
      }
      $script:result = Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'result ExitCode matches Invoke-DccExe return' {
      $script:result.ExitCode | Should -Be 7
    }

    It 'result Output matches Invoke-DccExe return' {
      $script:result.Output | Should -Be 'compiler error text'
    }

  }

  Context 'ExeOutputDir adds -E flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:exeOutputDir = Get-DccTestAbsPath 'Build' 'bin'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -ExeOutputDir $script:exeOutputDir
    }

    It 'includes the -E flag with the ExeOutputDir value' {
      ($script:capturedArgs -contains "-E$($script:exeOutputDir)") | Should -Be $true
    }

  }

  Context 'ExeOutputDir omitted adds no -E flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument starts with -E' {
      $script:capturedArgs | Where-Object { $_ -like '-E*' } | Should -BeNullOrEmpty
    }

  }

  Context 'DcuOutputDir adds -N0 flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:dcuOutputDir = Get-DccTestAbsPath 'Build' 'dcu'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -DcuOutputDir $script:dcuOutputDir
    }

    It 'includes the -N0 flag with the DcuOutputDir value' {
      ($script:capturedArgs -contains "-N0$($script:dcuOutputDir)") | Should -Be $true
    }

  }

  Context 'UnitSearchPath single entry adds -U flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:unitPath = Get-DccTestAbsPath 'Libs' 'MyLib'

      Invoke-DccProject `
        -CompilerPath    'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile     'C:\Projects\MyApp.dpr' `
        -Config          'Debug' `
        -Target          'Build' `
        -Verbosity       'normal' `
        -UnitSearchPath  @($script:unitPath)
    }

    It 'includes the -U flag with the single path' {
      ($script:capturedArgs -contains "-U$($script:unitPath)") | Should -Be $true
    }

  }

  Context 'UnitSearchPath multiple entries are joined with semicolons' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:unitPathA = Get-DccTestAbsPath 'Libs' 'A'
      $script:unitPathB = Get-DccTestAbsPath 'Libs' 'B'

      Invoke-DccProject `
        -CompilerPath    'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile     'C:\Projects\MyApp.dpr' `
        -Config          'Debug' `
        -Target          'Build' `
        -Verbosity       'normal' `
        -UnitSearchPath  @($script:unitPathA, $script:unitPathB)
    }

    It 'passes semicolon-separated -U argument' {
      ($script:capturedArgs -contains "-U$($script:unitPathA);$($script:unitPathB)") | Should -Be $true
    }

  }

  Context 'IncludePath single entry adds -I flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:includePath = Get-DccTestAbsPath 'Inc' 'Headers'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -IncludePath  @($script:includePath)
    }

    It 'includes the -I flag with the single path' {
      ($script:capturedArgs -contains "-I$($script:includePath)") | Should -Be $true
    }

  }

  Context 'IncludePath multiple entries are joined with semicolons' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:includePathA = Get-DccTestAbsPath 'Inc' 'A'
      $script:includePathB = Get-DccTestAbsPath 'Inc' 'B'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -IncludePath  @($script:includePathA, $script:includePathB)
    }

    It 'passes semicolon-separated -I argument' {
      ($script:capturedArgs -contains "-I$($script:includePathA);$($script:includePathB)") | Should -Be $true
    }

  }

  Context 'Namespace single entry adds a -NS flag with that value' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -Namespace    @('System')
    }

    It 'includes -NSSystem' {
      $script:capturedArgs | Should -Contain '-NSSystem'
    }

  }

  Context 'Namespace multiple entries are joined with semicolons into a single -NS flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -Namespace    @('System', 'Vcl', 'Vcl.Imaging')
    }

    It 'includes -NSSystem;Vcl;Vcl.Imaging as a single argument' {
      $script:capturedArgs | Should -Contain '-NSSystem;Vcl;Vcl.Imaging'
    }

  }

  Context 'Namespace omitted adds no -NS argument' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument starts with -NS' {
      ($script:capturedArgs | Where-Object { $_ -like '-NS*' }) | Should -BeNullOrEmpty
    }

  }

  Context 'Define omitted adds no extra -D argument beyond the config define' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'contains exactly one -D argument (the config define)' {
      @($script:capturedArgs | Where-Object { $_ -like '-D*' }).Count | Should -Be 1
    }

    It 'the only -D argument is -DDEBUG' {
      $script:capturedArgs | Should -Contain '-DDEBUG'
    }

  }

  Context 'Define single entry adds a -D flag with that value' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -Define       @('MYFLAG')
    }

    It 'includes -DMYFLAG' {
      $script:capturedArgs | Should -Contain '-DMYFLAG'
    }

  }

  Context 'Define multiple entries are joined with semicolons into a single -D flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -Define       @('MYFLAG', 'USE_JEDI_JCL')
    }

    It 'includes -DMYFLAG;USE_JEDI_JCL as a single argument' {
      $script:capturedArgs | Should -Contain '-DMYFLAG;USE_JEDI_JCL'
    }

  }

  Context 'NoConfig switch adds --no-config' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -NoConfig
    }

    It 'includes the --no-config argument' {
      $script:capturedArgs | Should -Contain '--no-config'
    }

  }

  Context 'NoConfig omitted adds no --no-config' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument equals --no-config' {
      $script:capturedArgs | Should -Not -Contain '--no-config'
    }

  }

  Context 'ResourcePath single entry adds -R flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:resPath = Get-DccTestAbsPath 'Res' 'Icons'

      Invoke-DccProject `
        -CompilerPath  'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile   'C:\Projects\MyApp.dpr' `
        -Config        'Debug' `
        -Target        'Build' `
        -Verbosity     'normal' `
        -ResourcePath  @($script:resPath)
    }

    It 'includes the -R flag with the single path' {
      ($script:capturedArgs -contains "-R$($script:resPath)") | Should -Be $true
    }

  }

  Context 'ResourcePath multiple entries are joined with semicolons' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:resPathA = Get-DccTestAbsPath 'Res' 'A'
      $script:resPathB = Get-DccTestAbsPath 'Res' 'B'

      Invoke-DccProject `
        -CompilerPath  'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile   'C:\Projects\MyApp.dpr' `
        -Config        'Debug' `
        -Target        'Build' `
        -Verbosity     'normal' `
        -ResourcePath  @($script:resPathA, $script:resPathB)
    }

    It 'passes semicolon-separated -R argument' {
      ($script:capturedArgs -contains "-R$($script:resPathA);$($script:resPathB)") | Should -Be $true
    }

  }

  Context 'ResourcePath omitted adds no -R flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument starts with -R' {
      $script:capturedArgs | Where-Object { $_ -like '-R*' } | Should -BeNullOrEmpty
    }

  }

  Context 'BplOutputDir adds -LE flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:bplOutputDir = Get-DccTestAbsPath 'Build' 'bpl'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyPkg.dpk' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -BplOutputDir $script:bplOutputDir
    }

    It 'includes the -LE flag with the BplOutputDir value' {
      ($script:capturedArgs -contains "-LE$($script:bplOutputDir)") | Should -Be $true
    }

  }

  Context 'DcpOutputDir adds -LN flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:dcpOutputDir = Get-DccTestAbsPath 'Build' 'dcp'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyPkg.dpk' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -DcpOutputDir $script:dcpOutputDir
    }

    It 'includes the -LN flag with the DcpOutputDir value' {
      ($script:capturedArgs -contains "-LN$($script:dcpOutputDir)") | Should -Be $true
    }

  }

  Context 'BpiOutputDir adds -NB flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:bpiOutputDir = Get-DccTestAbsPath 'Build' 'bpi'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyPkg.dpk' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -BpiOutputDir $script:bpiOutputDir
    }

    It 'includes the -NB flag with the BpiOutputDir value' {
      ($script:capturedArgs -contains "-NB$($script:bpiOutputDir)") | Should -Be $true
    }

  }

  Context 'package output dirs omitted add no -LE/-LN/-NB flags' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument starts with -LE' {
      $script:capturedArgs | Where-Object { $_ -like '-LE*' } | Should -BeNullOrEmpty
    }

    It 'no argument starts with -LN' {
      $script:capturedArgs | Where-Object { $_ -like '-LN*' } | Should -BeNullOrEmpty
    }

    It 'no argument starts with -NB' {
      $script:capturedArgs | Where-Object { $_ -like '-NB*' } | Should -BeNullOrEmpty
    }

  }

  Context 'LinkPackage single entry adds -LU flag' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -LinkPackage  @('rtl')
    }

    It 'includes -LUrtl' {
      $script:capturedArgs | Should -Contain '-LUrtl'
    }

  }

  Context 'LinkPackage multiple entries are joined with semicolons' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -LinkPackage  @('rtl', 'vcl')
    }

    It 'includes -LUrtl;vcl as a single argument' {
      $script:capturedArgs | Should -Contain '-LUrtl;vcl'
    }

  }

  Context 'LinkPackage omitted adds no -LU flag (static link is the default)' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument starts with -LU' {
      $script:capturedArgs | Where-Object { $_ -like '-LU*' } | Should -BeNullOrEmpty
    }

  }

  Context 'Linker adds --linker with the resolved path' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:linkerPath = Get-DccTestAbsPath 'Delphi' 'RADStudio37' 'bin64' 'dcc-ld.lld.exe'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -Linker       $script:linkerPath
    }

    It 'includes the --linker switch with the linker path' {
      $script:capturedArgs | Should -Contain "--linker:$($script:linkerPath)"
    }

  }

  Context 'Linker omitted adds no --linker switch' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument starts with --linker' {
      $script:capturedArgs | Where-Object { $_ -like '--linker*' } | Should -BeNullOrEmpty
    }

  }

  Context 'LibraryPath single entry adds --libpath' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:libPath = Get-DccTestAbsPath 'sysroot' 'lib'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -LibraryPath  @($script:libPath)
    }

    It 'includes the --libpath switch with the single path' {
      $script:capturedArgs | Should -Contain "--libpath:$($script:libPath)"
    }

  }

  Context 'LibraryPath multiple entries are joined with semicolons into ONE switch' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:libPathA = Get-DccTestAbsPath 'aaa'
      $script:libPathB = Get-DccTestAbsPath 'bbb'

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -LibraryPath  @($script:libPathA, $script:libPathB)
    }

    It 'passes a single semicolon-separated --libpath argument' {
      $script:capturedArgs | Should -Contain "--libpath:$($script:libPathA);$($script:libPathB)"
    }

    It 'does not emit one --libpath switch per entry' {
      @($script:capturedArgs | Where-Object { $_ -like '--libpath:*' }).Count | Should -Be 1
    }

  }

  Context 'LibraryPath omitted adds no --libpath switch' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument starts with --libpath' {
      $script:capturedArgs | Where-Object { $_ -like '--libpath*' } | Should -BeNullOrEmpty
    }

  }

  Context 'LinkerOption emits one --linker-option per array entry, verbatim' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath  'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile   'C:\Projects\MyApp.dpr' `
        -Config        'Debug' `
        -Target        'Build' `
        -Verbosity     'normal' `
        -LinkerOption  @('--as-needed', '-z now')
    }

    It 'emits one switch per entry' {
      @($script:capturedArgs | Where-Object { $_ -like '--linker-option:*' }).Count | Should -Be 2
    }

    It 'passes each value verbatim, including one containing a space' {
      $script:capturedArgs | Should -Contain '--linker-option:--as-needed'
      $script:capturedArgs | Should -Contain '--linker-option:-z now'
    }

    It 'preserves the relative order of the entries' {
      $first  = [array]::IndexOf($script:capturedArgs, '--linker-option:--as-needed')
      $second = [array]::IndexOf($script:capturedArgs, '--linker-option:-z now')
      $first  | Should -BeGreaterOrEqual 0
      $second | Should -BeGreaterThan $first
    }

  }

  Context 'LinkerOption omitted adds no --linker-option switch' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'no argument starts with --linker-option' {
      $script:capturedArgs | Where-Object { $_ -like '--linker-option*' } | Should -BeNullOrEmpty
    }

  }

  Context 'AllowUndefined adds --allow-undefined; omitted adds nothing' {

    BeforeAll {
      $script:withSwitch = $null
      $script:without    = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath    'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile     'C:\Projects\MyLib.dpr' `
        -Config          'Debug' `
        -Target          'Build' `
        -Verbosity       'normal' `
        -AllowUndefined
      $script:withSwitch = $script:capturedArgs

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile  'C:\Projects\MyLib.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
      $script:without = $script:capturedArgs
    }

    It 'includes --allow-undefined when the switch is set' {
      $script:withSwitch | Should -Contain '--allow-undefined'
    }

    It 'omits --allow-undefined when the switch is not set' {
      $script:without | Should -Not -Contain '--allow-undefined'
    }

  }

  Context 'TargetTriple adds --target; omitted adds nothing' {

    BeforeAll {
      $script:withTriple = $null
      $script:noTriple   = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath  'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile   'C:\Projects\MyApp.dpr' `
        -Config        'Debug' `
        -Target        'Build' `
        -Verbosity     'normal' `
        -TargetTriple  'x86_64-unknown-linux-gnu'
      $script:withTriple = $script:capturedArgs

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
      $script:noTriple = $script:capturedArgs
    }

    It 'includes the --target switch with the triple verbatim' {
      $script:withTriple | Should -Contain '--target:x86_64-unknown-linux-gnu'
    }

    It 'no argument starts with --target when omitted' {
      $script:noTriple | Where-Object { $_ -like '--target*' } | Should -BeNullOrEmpty
    }

  }

  Context 'ExtraArgs still come after the linker switches' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath   'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile    'C:\Projects\MyApp.dpr' `
        -Config         'Debug' `
        -Target         'Build' `
        -Verbosity      'normal' `
        -LinkerOption   @('--as-needed') `
        -AllowUndefined `
        -ExtraArgs      @('-JL')
    }

    It 'the -JL extra arg appears after --linker-option and --allow-undefined' {
      $extraIdx = [array]::IndexOf($script:capturedArgs, '-JL')
      $optIdx   = [array]::IndexOf($script:capturedArgs, '--linker-option:--as-needed')
      $undefIdx = [array]::IndexOf($script:capturedArgs, '--allow-undefined')
      $extraIdx | Should -BeGreaterThan $optIdx
      $extraIdx | Should -BeGreaterThan $undefIdx
    }

  }

  Context 'ExtraArgs single entry is appended verbatim' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -ExtraArgs    @('-$D0')
    }

    It 'includes the -$D0 argument as-is' {
      $script:capturedArgs | Should -Contain '-$D0'
    }

  }

  Context 'ExtraArgs multiple entries preserve array boundaries' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -ExtraArgs    @('-$D0', '-$L-', '-$C-', '-$Y-')
    }

    It 'passes each element as a distinct argument (no joining)' {
      $script:capturedArgs | Should -Contain '-$D0'
      $script:capturedArgs | Should -Contain '-$L-'
      $script:capturedArgs | Should -Contain '-$C-'
      $script:capturedArgs | Should -Contain '-$Y-'
    }

  }

  Context 'ExtraArgs element containing a space is not split' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -ExtraArgs    @('-Vraw with space')
    }

    It 'keeps the spaced value as a single argument' {
      $script:capturedArgs | Should -Contain '-Vraw with space'
    }

  }

  Context 'ExtraArgs are positioned after the modeled switches' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -Define       @('MYFLAG') `
        -ExtraArgs    @('-JL')
    }

    It 'the -JL extra arg appears after the modeled -DMYFLAG define' {
      $extraIdx = [array]::IndexOf($script:capturedArgs, '-JL')
      $defIdx   = [array]::IndexOf($script:capturedArgs, '-DMYFLAG')
      $extraIdx | Should -BeGreaterThan $defIdx
    }

  }

  Context 'ExtraArgs preserve their relative order' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal' `
        -ExtraArgs    @('-JL', '-V')
    }

    It '-JL precedes -V in the captured args' {
      $jlIdx = [array]::IndexOf($script:capturedArgs, '-JL')
      $vIdx  = [array]::IndexOf($script:capturedArgs, '-V')
      $jlIdx | Should -BeGreaterOrEqual 0
      $vIdx  | Should -BeGreaterThan $jlIdx
    }

  }

  Context 'ExtraArgs omitted adds nothing' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath 'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile  'C:\Projects\MyApp.dpr' `
        -Config       'Debug' `
        -Target       'Build' `
        -Verbosity    'normal'
    }

    It 'captured args contain only the project file and modeled switches' {
      # Project file + -DDEBUG only for this minimal invocation
      @($script:capturedArgs).Count | Should -Be 2
      $script:capturedArgs[0] | Should -Be 'C:\Projects\MyApp.dpr'
      $script:capturedArgs | Should -Contain '-DDEBUG'
    }

  }

}

Describe 'Main flow -- pre-compiler validation (no DCC invoked)' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    $script:scriptPath = Get-DccBuildScriptPath
  }

  Context 'exits 3 when no rootDir is provided and no pipeline input' {

    BeforeAll {
      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\MyApp.dpr'
      )
    }

    It 'exit code is 3' {
      $script:result.ExitCode | Should -Be 3
    }

    It 'stderr contains helpful message' {
      $script:result.StdErr -join ' ' | Should -Match 'root dir'
    }

  }

  Context 'exits 3 when rootDir directory does not exist on disk' {

    BeforeAll {
      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\MyApp.dpr',
        '-RootDir',     'C:\DoesNotExist\AtAll\9999'
      )
    }

    It 'exit code is 3' {
      $script:result.ExitCode | Should -Be 3
    }

    It 'stderr mentions the missing directory' {
      $script:result.StdErr -join ' ' | Should -Match 'not found'
    }

  }

  Context 'exits 3 when rootDir exists but rsvars.bat is absent' {

    BeforeAll {
      # Use a real directory that exists on all platforms but has no rsvars.bat
      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\MyApp.dpr',
        '-RootDir',     ([System.IO.Path]::GetTempPath()),
        '-Platform',    'Win32'
      )
    }

    It 'exit code is 3' {
      $script:result.ExitCode | Should -Be 3
    }

    It 'stderr mentions rsvars.bat' {
      $script:result.StdErr -join ' ' | Should -Match 'rsvars\.bat'
    }

  }

  Context 'exits 3 when rsvars.bat exists but compiler exe is absent' {

    BeforeAll {
      # Seed rsvars.bat but not dcc32.exe
      $script:tempRoot    = Join-Path ([System.IO.Path]::GetTempPath()) 'delphi-dccbuild-rsvars-test'
      $script:tempBin     = Join-Path $script:tempRoot 'bin'
      $null = New-Item -ItemType Directory -Path $script:tempBin -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'rsvars.bat') -Force

      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\MyApp.dpr',
        '-RootDir',     $script:tempRoot,
        '-Platform',    'Win32'
      )
    }

    AfterAll {
      Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'exit code is 3' {
      $script:result.ExitCode | Should -Be 3
    }

    It 'stderr mentions the compiler name' {
      $script:result.StdErr -join ' ' | Should -Match 'dcc32'
    }

  }

  Context 'exits 3 naming BOTH probed locations when a 64-bit compiler is absent' {

    BeforeAll {
      # Seed rsvars.bat but neither bin\dcc64.exe nor bin64\dcc64.exe.  Win64 is
      # probed in both locations, so the failure must cite both -- reporting only
      # bin64 is what made issue #23 look like "this toolchain has no dcc64".
      $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'delphi-dccbuild-nodcc64-test'
      $script:tempBin  = Join-Path $script:tempRoot 'bin'
      $null = New-Item -ItemType Directory -Path $script:tempBin -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'rsvars.bat') -Force

      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\MyApp.dpr',
        '-RootDir',     $script:tempRoot,
        '-Platform',    'Win64'
      )
    }

    AfterAll {
      Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'exit code is 3' {
      $script:result.ExitCode | Should -Be 3
    }

    It 'stderr names the bin64 candidate' {
      $script:result.StdErr -join ' ' | Should -Match ([regex]::Escape([System.IO.Path]::Combine('bin64', 'dcc64.exe')))
    }

    It 'stderr names the bin candidate as well' {
      $script:result.StdErr -join ' ' | Should -Match ([regex]::Escape([System.IO.Path]::Combine('bin', 'dcc64.exe')))
    }

  }

  Context 'accepts a Win64 toolchain whose dcc64.exe lives in bin (XE2 .. 11 Alexandria)' {

    BeforeAll {
      # Seed rsvars.bat and bin\dcc64.exe only -- the shape of every portable
      # toolchain before 12 Athens.  Validation must get past the compiler check
      # and fail on the absent project file (exit 4), not on the compiler (3).
      $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'delphi-dccbuild-dcc64-in-bin-test'
      $script:tempBin  = Join-Path $script:tempRoot 'bin'
      $null = New-Item -ItemType Directory -Path $script:tempBin -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'rsvars.bat') -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'dcc64.exe') -Force

      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\DoesNotExist.dpr',
        '-RootDir',     $script:tempRoot,
        '-Platform',    'Win64'
      )
    }

    AfterAll {
      Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'exit code is 4 (reached the project-file check, not blocked on the compiler)' {
      $script:result.ExitCode | Should -Be 4
    }

    It 'stderr does not mention the compiler' {
      $script:result.StdErr -join ' ' | Should -Not -Match 'dcc64'
    }

  }

  Context 'exits 4 when rsvars.bat and compiler exist but project file does not' {

    BeforeAll {
      # Seed both rsvars.bat and dcc32.exe so all installation checks pass
      $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'delphi-dccbuild-test'
      $script:tempBin  = Join-Path $script:tempRoot 'bin'
      $null = New-Item -ItemType Directory -Path $script:tempBin -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'rsvars.bat') -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'dcc32.exe') -Force

      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\DoesNotExist.dpr',
        '-RootDir',     $script:tempRoot,
        '-Platform',    'Win32'
      )
    }

    AfterAll {
      Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'exit code is 4' {
      $script:result.ExitCode | Should -Be 4
    }

    It 'stderr mentions the missing project file' {
      $script:result.StdErr -join ' ' | Should -Match 'not found'
    }

  }

  Context 'a missing .cfg is reported, not fatal and not silent (issue #24)' {

    # A build that runs without a config is not an error -- -NoConfig does it on
    # purpose, and trimmed toolchains ship without one -- but it must not be
    # SILENT: the resulting F1027 names a missing unit rather than the missing
    # config, which is what makes it hard to attribute. It is reported on the
    # result object rather than as a warning, because Write-Warning lands on
    # STDOUT in a redirected child process and would corrupt the -Format json
    # line written there. These cases stop at the missing project file (exit 4),
    # so they assert the resolution reached that point rather than failing on the
    # config.

    BeforeAll {
      $script:noCfgRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'delphi-dccbuild-nocfg-test'
      $noCfgBin         = Join-Path $script:noCfgRoot 'bin'
      $null = New-Item -ItemType Directory -Path $noCfgBin -Force
      $null = New-Item -ItemType File -Path (Join-Path $noCfgBin 'rsvars.bat') -Force
      $null = New-Item -ItemType File -Path (Join-Path $noCfgBin 'dcc32.exe') -Force

      $script:noCfgResult = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\DoesNotExist.dpr', '-RootDir', $script:noCfgRoot, '-Platform', 'Win32'
      )
    }

    AfterAll {
      Remove-Item -LiteralPath $script:noCfgRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'a compiler with no .cfg beside it is not fatal -- it reaches the project-file check' {
      $script:noCfgResult.ExitCode | Should -Be 4
      $script:noCfgResult.StdErr -join ' ' | Should -Match 'Project file not found'
    }

    It 'does not emit a warning line, which would land on stdout and corrupt -Format json' {
      # Measured: Write-Warning from a `pwsh -File` child goes to STDOUT, not
      # stderr. -Format json writes its single JSON line there too.
      ($script:noCfgResult.StdOut + $script:noCfgResult.StdErr) -join ' ' | Should -Not -Match 'WARNING:'
    }

  }

  Context '-SkipRsvars bypasses the rsvars.bat requirement' {

    BeforeAll {
      # Seed dcc32.exe but deliberately NO rsvars.bat.  Without -SkipRsvars this
      # would exit 3 (rsvars absent); with it, validation proceeds past rsvars
      # to the project-file check, so a missing project file yields exit 4.
      $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'delphi-dccbuild-skiprsvars-test'
      $script:tempBin  = Join-Path $script:tempRoot 'bin'
      $null = New-Item -ItemType Directory -Path $script:tempBin -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'dcc32.exe') -Force

      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\DoesNotExist.dpr',
        '-RootDir',     $script:tempRoot,
        '-Platform',    'Win32',
        '-SkipRsvars'
      )
    }

    AfterAll {
      Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'exit code is 4 (reached the project-file check, not blocked on rsvars)' {
      $script:result.ExitCode | Should -Be 4
    }

    It 'stderr does not mention rsvars.bat' {
      $script:result.StdErr -join ' ' | Should -Not -Match 'rsvars\.bat'
    }

    It 'stderr mentions the missing project file' {
      $script:result.StdErr -join ' ' | Should -Match 'not found'
    }

  }

  Context '-SkipRsvars still requires the compiler exe' {

    BeforeAll {
      # No rsvars.bat and no dcc32.exe.  -SkipRsvars bypasses rsvars but the
      # compiler must still exist, so this exits 3 citing the compiler.
      $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'delphi-dccbuild-skiprsvars-nocc-test'
      $script:tempBin  = Join-Path $script:tempRoot 'bin'
      $null = New-Item -ItemType Directory -Path $script:tempBin -Force

      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile', 'C:\Fake\MyApp.dpr',
        '-RootDir',     $script:tempRoot,
        '-Platform',    'Win32',
        '-SkipRsvars'
      )
    }

    AfterAll {
      Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'exit code is 3' {
      $script:result.ExitCode | Should -Be 3
    }

    It 'stderr mentions the compiler name' {
      $script:result.StdErr -join ' ' | Should -Match 'dcc32'
    }

  }

  Context 'exits 6 when an output directory cannot be created' {

    BeforeAll {
      # Seed a full, valid installation (rsvars.bat + dcc32.exe) and a real
      # project file so validation passes to the output-dir creation step.
      $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'delphi-dccbuild-outdir-test'
      $script:tempBin  = Join-Path $script:tempRoot 'bin'
      $null = New-Item -ItemType Directory -Path $script:tempBin -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'rsvars.bat') -Force
      $null = New-Item -ItemType File -Path (Join-Path $script:tempBin 'dcc32.exe') -Force

      $script:projFile = Join-Path $script:tempRoot 'MyApp.dpr'
      $null = New-Item -ItemType File -Path $script:projFile -Force

      # Point -ExeOutputDir at a path already occupied by a FILE, so directory
      # creation fails before the compiler is ever invoked.
      $script:inTheWay = Join-Path $script:tempRoot 'occupied'
      $null = New-Item -ItemType File -Path $script:inTheWay -Force

      $script:result = Invoke-ToolProcess -ScriptPath $script:scriptPath -Arguments @(
        '-ProjectFile',  $script:projFile,
        '-RootDir',      $script:tempRoot,
        '-Platform',     'Win32',
        '-ExeOutputDir', $script:inTheWay
      )
    }

    AfterAll {
      Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'exit code is 6' {
      $script:result.ExitCode | Should -Be 6
    }

    It 'stderr names the failed output directory' {
      $script:result.StdErr -join ' ' | Should -Match 'Failed to create output directory'
    }

  }

}

Describe 'Resolve-WorkingDirectory' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'defaults to the folder of the resolved project file when WorkingDirectory is empty' {
    $proj = Get-DccTestAbsPath 'Projects' 'Sub' 'MyApp.dpr'
    $result = Resolve-WorkingDirectory -WorkingDirectory '' -ProjectFile $proj
    $result | Should -Be (Get-DccTestAbsPath 'Projects' 'Sub')
  }

  It 'defaults to the project folder when WorkingDirectory is whitespace' {
    $proj = Get-DccTestAbsPath 'Projects' 'Sub' 'MyApp.dpr'
    $result = Resolve-WorkingDirectory -WorkingDirectory '   ' -ProjectFile $proj
    $result | Should -Be (Get-DccTestAbsPath 'Projects' 'Sub')
  }

  It 'returns an explicit absolute WorkingDirectory unchanged' {
    $dir = Get-DccTestAbsPath 'Other' 'Work'
    $proj = Get-DccTestAbsPath 'Projects' 'Sub' 'MyApp.dpr'
    $result = Resolve-WorkingDirectory -WorkingDirectory $dir -ProjectFile $proj
    $result | Should -Be $dir
  }

  It 'resolves an explicit relative WorkingDirectory to absolute against the process CWD' {
    $anchor = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'dccbuild-wd-anchor')
    $null = New-Item -ItemType Directory -Path $anchor -Force
    $originalEnvCwd = [System.Environment]::CurrentDirectory
    try {
      [System.Environment]::CurrentDirectory = $anchor
      $result = Resolve-WorkingDirectory -WorkingDirectory 'relsub' -ProjectFile (Get-DccTestAbsPath 'Projects' 'MyApp.dpr')
      $result | Should -Be ([System.IO.Path]::Combine([System.IO.Path]::GetFullPath($anchor), 'relsub'))
    }
    finally {
      [System.Environment]::CurrentDirectory = $originalEnvCwd
      Remove-Item -LiteralPath $anchor -Recurse -Force -ErrorAction SilentlyContinue
    }
  }

}

Describe 'Resolve-DccPath / Resolve-DccPaths' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'passes an empty string through unchanged' {
    Resolve-DccPath -Path '' | Should -Be ''
  }

  It 'passes whitespace through unchanged' {
    Resolve-DccPath -Path '   ' | Should -Be '   '
  }

  It 'returns an absolute path unchanged' {
    $abs = Get-DccTestAbsPath 'Abs' 'Path'
    Resolve-DccPath -Path $abs | Should -Be $abs
  }

  It 'resolves a relative path to absolute against the process CWD' {
    $anchor = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'dccbuild-path-anchor')
    $null = New-Item -ItemType Directory -Path $anchor -Force
    $originalEnvCwd = [System.Environment]::CurrentDirectory
    try {
      [System.Environment]::CurrentDirectory = $anchor
      Resolve-DccPath -Path (Get-DccTestRelPath 'out' 'bin') |
        Should -Be ([System.IO.Path]::Combine([System.IO.Path]::GetFullPath($anchor), 'out', 'bin'))
    }
    finally {
      [System.Environment]::CurrentDirectory = $originalEnvCwd
      Remove-Item -LiteralPath $anchor -Recurse -Force -ErrorAction SilentlyContinue
    }
  }

  It 'returns an empty array for an empty input array' {
    $result = @(Resolve-DccPaths -Paths @())
    $result.Count | Should -Be 0
  }

  It 'resolves each entry of a multi-entry array' {
    $a = Get-DccTestAbsPath 'Libs' 'A'
    $b = Get-DccTestAbsPath 'Libs' 'B'
    $result = @(Resolve-DccPaths -Paths @($a, $b))
    $result.Count | Should -Be 2
    $result[0] | Should -Be $a
    $result[1] | Should -Be $b
  }

}

Describe 'New-DccOutputDirectory' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
    $script:sandbox = Join-Path ([System.IO.Path]::GetTempPath()) 'dccbuild-outdir-test'
  }

  BeforeEach {
    Remove-Item -LiteralPath $script:sandbox -Recurse -Force -ErrorAction SilentlyContinue
    $null = New-Item -ItemType Directory -Path $script:sandbox -Force
  }

  AfterAll {
    Remove-Item -LiteralPath $script:sandbox -Recurse -Force -ErrorAction SilentlyContinue
  }

  It 'creates a missing directory' {
    $target = Join-Path $script:sandbox 'bin'
    New-DccOutputDirectory -Directories @($target)
    Test-Path -LiteralPath $target -PathType Container | Should -BeTrue
  }

  It 'creates nested missing directories' {
    $target = Join-Path $script:sandbox 'out\win32\release'
    New-DccOutputDirectory -Directories @($target)
    Test-Path -LiteralPath $target -PathType Container | Should -BeTrue
  }

  It 'creates all supplied directories' {
    $a = Join-Path $script:sandbox 'exe'
    $b = Join-Path $script:sandbox 'dcu'
    $c = Join-Path $script:sandbox 'bpl'
    New-DccOutputDirectory -Directories @($a, $b, $c)
    Test-Path -LiteralPath $a -PathType Container | Should -BeTrue
    Test-Path -LiteralPath $b -PathType Container | Should -BeTrue
    Test-Path -LiteralPath $c -PathType Container | Should -BeTrue
  }

  It 'is idempotent for an existing directory (no throw)' {
    $target = Join-Path $script:sandbox 'exists'
    $null = New-Item -ItemType Directory -Path $target -Force
    { New-DccOutputDirectory -Directories @($target) } | Should -Not -Throw
    Test-Path -LiteralPath $target -PathType Container | Should -BeTrue
  }

  It 'skips null / empty / whitespace entries and creates nothing for them' {
    { New-DccOutputDirectory -Directories @($null, '', '   ') } | Should -Not -Throw
    # Only the sandbox itself should exist; no stray children were created.
    @(Get-ChildItem -LiteralPath $script:sandbox).Count | Should -Be 0
  }

  It 'throws a clear message when a file already occupies the path' {
    $inTheWay = Join-Path $script:sandbox 'occupied'
    $null = New-Item -ItemType File -Path $inTheWay -Force
    { New-DccOutputDirectory -Directories @($inTheWay) } |
      Should -Throw -ExpectedMessage "*Failed to create output directory: $inTheWay*"
  }

}

Describe 'Invoke-DccProject -- working directory and relative-path anchoring' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  Context 'WorkingDirectory is forwarded to Invoke-DccExe' {

    BeforeAll {
      $script:capturedWorkingDir = $null
      Mock Invoke-DccExe {
        $script:capturedWorkingDir = $WorkingDirectory
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      Invoke-DccProject `
        -CompilerPath     'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile      'C:\Projects\MyApp.dpr' `
        -Config           'Debug' `
        -Target           'Build' `
        -Verbosity        'normal' `
        -WorkingDirectory 'C:\Work\Dir'
    }

    It 'passes the WorkingDirectory to Invoke-DccExe' {
      $script:capturedWorkingDir | Should -Be 'C:\Work\Dir'
    }

  }

  Context 'relative ExeOutputDir is anchored to the caller CWD, not the project dir' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:anchor = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'dccbuild-exeout-anchor')
      $null = New-Item -ItemType Directory -Path $script:anchor -Force
      $script:originalEnvCwd = [System.Environment]::CurrentDirectory
      [System.Environment]::CurrentDirectory = $script:anchor

      $script:projDir = Get-DccTestAbsPath 'Projects' 'Deep'

      Invoke-DccProject `
        -CompilerPath     'C:\RAD\Studio\23.0\bin\dcc32.exe' `
        -ProjectFile      (Get-DccTestAbsPath 'Projects' 'Deep' 'MyApp.dpr') `
        -Config           'Debug' `
        -Target           'Build' `
        -Verbosity        'normal' `
        -ExeOutputDir     (Get-DccTestRelPath 'out' 'bin') `
        -WorkingDirectory $script:projDir
    }

    AfterAll {
      [System.Environment]::CurrentDirectory = $script:originalEnvCwd
      Remove-Item -LiteralPath $script:anchor -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'emits -E resolved against the caller CWD (temp anchor), not the project folder' {
      $expected = '-E' + [System.IO.Path]::Combine([System.IO.Path]::GetFullPath($script:anchor), 'out', 'bin')
      $script:capturedArgs | Should -Contain $expected
    }

    It 'does not anchor the output under the project folder' {
      $underProject = [System.IO.Path]::Combine($script:projDir, 'out')
      ($script:capturedArgs | Where-Object { $_ -like "*$underProject*" }) | Should -BeNullOrEmpty
    }

  }

  Context 'relative Linker / LibraryPath anchor to the caller CWD, not the project dir' {

    BeforeAll {
      $script:capturedArgs = $null
      Mock Invoke-DccExe {
        $script:capturedArgs = $Arguments
        return [pscustomobject]@{ ExitCode = 0; Output = '' }
      }

      $script:lnkAnchor = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'dccbuild-linker-anchor')
      $null = New-Item -ItemType Directory -Path $script:lnkAnchor -Force
      $script:lnkOriginalEnvCwd = [System.Environment]::CurrentDirectory
      [System.Environment]::CurrentDirectory = $script:lnkAnchor

      $script:lnkProjDir = Get-DccTestAbsPath 'Projects' 'Deep'

      Invoke-DccProject `
        -CompilerPath     'C:\RAD\Studio\37.0\bin64\dcclinux64.exe' `
        -ProjectFile      (Get-DccTestAbsPath 'Projects' 'Deep' 'MyApp.dpr') `
        -Config           'Debug' `
        -Target           'Build' `
        -Verbosity        'normal' `
        -Linker           (Get-DccTestRelPath 'tools' 'dcc-ld.lld.exe') `
        -LibraryPath      @(Get-DccTestRelPath 'sysroot' 'lib') `
        -LinkerOption     @('--as-needed') `
        -TargetTriple     'x86_64-unknown-linux-gnu' `
        -WorkingDirectory $script:lnkProjDir
    }

    AfterAll {
      [System.Environment]::CurrentDirectory = $script:lnkOriginalEnvCwd
      Remove-Item -LiteralPath $script:lnkAnchor -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'emits --linker resolved against the caller CWD (temp anchor)' {
      $expected = '--linker:' + [System.IO.Path]::Combine([System.IO.Path]::GetFullPath($script:lnkAnchor), 'tools', 'dcc-ld.lld.exe')
      $script:capturedArgs | Should -Contain $expected
    }

    It 'emits --libpath resolved against the caller CWD (temp anchor)' {
      $expected = '--libpath:' + [System.IO.Path]::Combine([System.IO.Path]::GetFullPath($script:lnkAnchor), 'sysroot', 'lib')
      $script:capturedArgs | Should -Contain $expected
    }

    It 'does not anchor the linker or library path under the project folder' {
      $toolsUnderProject   = [System.IO.Path]::Combine($script:lnkProjDir, 'tools')
      $sysrootUnderProject = [System.IO.Path]::Combine($script:lnkProjDir, 'sysroot')
      ($script:capturedArgs | Where-Object { $_ -like "*$toolsUnderProject*" -or $_ -like "*$sysrootUnderProject*" }) | Should -BeNullOrEmpty
    }

    It 'leaves --linker-option untouched (not treated as a path)' {
      $script:capturedArgs | Should -Contain '--linker-option:--as-needed'
    }

    It 'leaves --target untouched (not treated as a path)' {
      $script:capturedArgs | Should -Contain '--target:x86_64-unknown-linux-gnu'
    }

  }

}

Describe 'Invoke-DccExe -- working directory is applied to the child process and restored' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  # These tests invoke cmd.exe (not a Delphi compiler) purely to observe the
  # working directory a native child process actually inherits -- the exact
  # Windows PowerShell 5.1 behavior the -WorkingDirectory feature depends on.
  Context 'child process runs in the requested working directory' -Skip:(-not $IsWindows) {

    BeforeAll {
      $script:workDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'dccbuild-exe-cwd')
      $null = New-Item -ItemType Directory -Path $script:workDir -Force
      $script:expectedDir = [System.IO.Path]::GetFullPath($script:workDir).TrimEnd('\')
      $script:originalEnvCwd = [System.Environment]::CurrentDirectory

      # `cmd /c cd` prints the child's current directory.
      $script:result = Invoke-DccExe -CompilerPath $env:ComSpec -Arguments @('/c', 'cd') -WorkingDirectory $script:workDir
    }

    AfterAll {
      Remove-Item -LiteralPath $script:workDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'exits 0' {
      $script:result.ExitCode | Should -Be 0
    }

    It 'the child reported the requested working directory' {
      $script:result.Output.Trim() | Should -Be $script:expectedDir
    }

    It 'restores [Environment]::CurrentDirectory afterward' {
      [System.Environment]::CurrentDirectory | Should -Be $script:originalEnvCwd
    }

  }

  Context 'working directory is restored even when the child exits non-zero' -Skip:(-not $IsWindows) {

    BeforeAll {
      $script:workDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'dccbuild-exe-cwd-fail')
      $null = New-Item -ItemType Directory -Path $script:workDir -Force
      $script:originalEnvCwd = [System.Environment]::CurrentDirectory

      $script:result = Invoke-DccExe -CompilerPath $env:ComSpec -Arguments @('/c', 'exit 7') -WorkingDirectory $script:workDir
    }

    AfterAll {
      Remove-Item -LiteralPath $script:workDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'propagates the non-zero exit code' {
      $script:result.ExitCode | Should -Be 7
    }

    It 'still restores [Environment]::CurrentDirectory' {
      [System.Environment]::CurrentDirectory | Should -Be $script:originalEnvCwd
    }

  }

  Context 'omitting WorkingDirectory leaves the process CWD untouched' -Skip:(-not $IsWindows) {

    BeforeAll {
      $script:originalEnvCwd = [System.Environment]::CurrentDirectory
      $script:result = Invoke-DccExe -CompilerPath $env:ComSpec -Arguments @('/c', 'exit 0')
    }

    It 'exits 0' {
      $script:result.ExitCode | Should -Be 0
    }

    It 'does not change [Environment]::CurrentDirectory' {
      [System.Environment]::CurrentDirectory | Should -Be $script:originalEnvCwd
    }

  }

}

Describe 'Invoke-DccExe -- output is captured (tee), even under -ShowOutput' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  # Regression guard for the blocking defect where -ShowOutput returned
  # Output = $null, starving Get-DccBuildCount so module-driven DCCBuild (which
  # always passes -ShowOutput via Invoke-BuildPipeline) reported warnings = 0
  # regardless of reality.  cmd.exe stands in for the compiler and emits a token
  # that looks like a dcc32 warning code (W1035).
  Context 'captures output under -ShowOutput so the warning tally still works' -Skip:(-not $IsWindows) {

    BeforeAll {
      $script:result = Invoke-DccExe -CompilerPath $env:ComSpec -Arguments @('/c', 'echo', 'W1035') -ShowOutput
      $script:counts = Get-DccBuildCount -Output $script:result.Output
    }

    It 'exits 0' {
      $script:result.ExitCode | Should -Be 0
    }

    It 'Output is captured (not null) under -ShowOutput' {
      $script:result.Output | Should -Not -BeNullOrEmpty
    }

    It 'Output contains the emitted diagnostic token' {
      $script:result.Output | Should -Match 'W1035'
    }

    It 'the captured output feeds Get-DccBuildCount to a real count' {
      $script:counts.Warnings | Should -Be 1
    }

  }

  Context 'captures output without -ShowOutput as well' -Skip:(-not $IsWindows) {

    BeforeAll {
      $script:result = Invoke-DccExe -CompilerPath $env:ComSpec -Arguments @('/c', 'echo', 'W1035')
    }

    It 'Output contains the emitted diagnostic token' {
      $script:result.Output | Should -Match 'W1035'
    }

  }

  Context 'streams to the host only under -ShowOutput' -Skip:(-not $IsWindows) {

    It 'writes the line to the information stream when -ShowOutput is set' {
      $records = Invoke-DccExe -CompilerPath $env:ComSpec -Arguments @('/c', 'echo', 'STREAMED_ON') -ShowOutput 6>&1
      $info = $records | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }
      (($info | ForEach-Object { $_.ToString() }) -join "`n") | Should -Match 'STREAMED_ON'
    }

    It 'writes nothing to the information stream when -ShowOutput is omitted' {
      $records = Invoke-DccExe -CompilerPath $env:ComSpec -Arguments @('/c', 'echo', 'STREAMED_OFF') 6>&1
      $info = $records | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }
      (($info | ForEach-Object { $_.ToString() }) -join "`n") | Should -Not -Match 'STREAMED_OFF'
    }

  }

}

Describe 'Write-DccResult -- OutputFile / Format' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)

    $script:sampleResult = [pscustomobject]@{
      scriptVersion = '0.4.8'
      projectFile   = 'C:\Projects\MyApp.dpr'
      platform      = 'Win32'
      config        = 'Debug'
      exitCode      = 0
      success       = $true
      output        = 'compile ok'
    }
  }

  Context 'default (Format object, no OutputFile) emits the object to the pipeline' {

    BeforeAll {
      $script:out = Write-DccResult -ResultObject $script:sampleResult -OutputFile '' -Format 'object'
    }

    It 'emits a single object (not a JSON string)' {
      @($script:out).Count | Should -Be 1
      $script:out | Should -BeOfType [System.Management.Automation.PSCustomObject]
    }

    It 'the emitted object retains its fields' {
      $script:out.projectFile | Should -Be 'C:\Projects\MyApp.dpr'
      $script:out.exitCode    | Should -Be 0
      $script:out.success     | Should -BeTrue
    }

  }

  Context 'Format json emits a single compressed JSON line' {

    BeforeAll {
      $script:out = Write-DccResult -ResultObject $script:sampleResult -OutputFile '' -Format 'json'
    }

    It 'emits a string, not an object' {
      $script:out | Should -BeOfType [string]
    }

    It 'is a single compressed line (no embedded newlines)' {
      @($script:out).Count | Should -Be 1
      $script:out | Should -Not -Match "`n"
    }

    It 'round-trips to an object whose fields match the source' {
      $parsed = $script:out | ConvertFrom-Json
      $parsed.projectFile | Should -Be 'C:\Projects\MyApp.dpr'
      $parsed.platform    | Should -Be 'Win32'
      $parsed.exitCode    | Should -Be 0
      $parsed.success     | Should -BeTrue
    }

  }

  Context 'OutputFile writes the result as JSON to the given path' {

    BeforeAll {
      $script:tempFile = Join-Path ([System.IO.Path]::GetTempPath()) 'dccbuild-outputfile-test.json'
      Remove-Item -LiteralPath $script:tempFile -Force -ErrorAction SilentlyContinue

      # Format object (default) so we also confirm the file is written
      # independently of the pipeline format.
      $script:out = Write-DccResult -ResultObject $script:sampleResult -OutputFile $script:tempFile -Format 'object'
    }

    AfterAll {
      Remove-Item -LiteralPath $script:tempFile -Force -ErrorAction SilentlyContinue
    }

    It 'creates the output file' {
      Test-Path -LiteralPath $script:tempFile | Should -BeTrue
    }

    It 'the file contents round-trip to an object whose fields match the source' {
      $parsed = Get-Content -LiteralPath $script:tempFile -Raw | ConvertFrom-Json
      $parsed.projectFile | Should -Be 'C:\Projects\MyApp.dpr'
      $parsed.config      | Should -Be 'Debug'
      $parsed.success     | Should -BeTrue
    }

    It 'the file is a single compressed JSON line' {
      $lines = Get-Content -LiteralPath $script:tempFile
      @($lines).Count | Should -Be 1
    }

    It 'still emits the object to the pipeline (Format object)' {
      $script:out | Should -BeOfType [System.Management.Automation.PSCustomObject]
      $script:out.projectFile | Should -Be 'C:\Projects\MyApp.dpr'
    }

  }

}

Describe 'Get-DccBuildCount' {

  BeforeAll {
    . "$PSScriptRoot/TestHelpers.ps1"
    . (Get-DccBuildScriptPath)
  }

  It 'returns 0 / 0 / 0 for null output' {
    $result = Get-DccBuildCount -Output $null
    $result.Hints    | Should -Be 0
    $result.Warnings | Should -Be 0
    $result.Errors   | Should -Be 0
  }

  It 'returns 0 / 0 / 0 for empty output' {
    $result = Get-DccBuildCount -Output ''
    $result.Hints    | Should -Be 0
    $result.Warnings | Should -Be 0
    $result.Errors   | Should -Be 0
  }

  It 'returns 0 / 0 / 0 for whitespace-only output' {
    $result = Get-DccBuildCount -Output "   `r`n `t"
    $result.Hints    | Should -Be 0
    $result.Warnings | Should -Be 0
    $result.Errors   | Should -Be 0
  }

  It 'returns 0 / 0 / 0 for clean output with no diagnostic codes' {
    $out = @(
      'Embarcadero Delphi for Win32 compiler version 35.0',
      'Copyright (c) 1983,2022 Embarcadero Technologies, Inc.',
      '55628 lines, 1.23 seconds, 123456 bytes code, 7890 bytes data.'
    ) -join "`r`n"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 0
    $result.Warnings | Should -Be 0
    $result.Errors   | Should -Be 0
  }

  It 'counts each W#### line as a warning' {
    $out = @(
      "MyUnit.pas(12): W1002 Symbol 'Foo' is specific to a platform",
      "MyUnit.pas(20): W1036 Variable 'Bar' might not have been initialized"
    ) -join "`r`n"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 0
    $result.Warnings | Should -Be 2
    $result.Errors   | Should -Be 0
  }

  It 'counts each E#### line as an error' {
    $out = @(
      "MyUnit.pas(30): E2003 Undeclared identifier: 'Baz'",
      "MyUnit.pas(31): E2003 Undeclared identifier: 'Qux'"
    ) -join "`r`n"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 0
    $result.Warnings | Should -Be 0
    $result.Errors   | Should -Be 2
  }

  It 'folds F#### (fatal) into the error count' {
    $out = "MyProj.dpr(5): F1026 File not found: 'Missing.dcu'"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 0
    $result.Warnings | Should -Be 0
    $result.Errors   | Should -Be 1
  }

  It 'counts E#### and F#### together as errors' {
    $out = @(
      "MyUnit.pas(30): E2003 Undeclared identifier: 'Baz'",
      "MyProj.dpr(5): F2063 Could not compile used unit 'MyUnit.pas'"
    ) -join "`r`n"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 0
    $result.Warnings | Should -Be 0
    $result.Errors   | Should -Be 2
  }

  # The pre-#21 name of this test was 'does not count hints (H####) as warnings
  # or errors', and that half of the contract is deliberately still asserted
  # here: #21 added a third count, it did not move hints into either of the
  # other two.  A caller that wants msbuild's reading (where a Delphi hint IS
  # part of the "N Warning(s)" total) adds Hints to Warnings itself.
  It 'counts each H#### line as a hint, and as neither a warning nor an error' {
    $out = @(
      "MyUnit.pas(8): H2164 Variable 'Unused' is declared but never used in 'DoStuff'",
      "MyUnit.pas(9): H2077 Value assigned to 'X' never used"
    ) -join "`r`n"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 2
    $result.Warnings | Should -Be 0
    $result.Errors   | Should -Be 0
  }

  # The documented heuristic, asserted in the direction the script claims is
  # safe: a bare code anywhere in the text is counted, so a quoted code inflates
  # the tally rather than hiding one.  For the "equals zero" gates these counts
  # feed, that can fail a clean build but can never pass a dirty one -- which is
  # the trade the comment beside the patterns makes explicit.
  It 'counts an H code quoted inside another diagnostic (documented heuristic)' {
    $out = "MyUnit.pas(3): W1000 Symbol 'H2164' is deprecated"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 1
    $result.Warnings | Should -Be 1
    $result.Errors   | Should -Be 0
  }

  # Severity letters must not poach each other: each pattern is anchored to its
  # own letter, so a log carrying all four kinds splits three ways with nothing
  # double-counted and nothing dropped.
  It 'keeps the three counts disjoint across all four severity letters' {
    $out = @(
      "A.pas(1): H2077 Value assigned to 'X' never used",
      "A.pas(2): W1036 Variable 'Y' might not have been initialized",
      "A.pas(3): E2003 Undeclared identifier: 'Z'",
      "A.dpr(4): F2063 Could not compile used unit 'A.pas'"
    ) -join "`r`n"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 1
    $result.Warnings | Should -Be 1
    $result.Errors   | Should -Be 2
    ($result.Hints + $result.Warnings + $result.Errors) | Should -Be 4
  }

  It 'counts a realistic mixed build log correctly' {
    $out = @(
      'Embarcadero Delphi for Win32 compiler version 35.0',
      'Copyright (c) 1983,2022 Embarcadero Technologies, Inc.',
      "Main.pas(8): H2164 Variable 'Unused' is declared but never used",
      "Main.pas(12): W1002 Symbol 'Foo' is specific to a platform",
      "Main.pas(20): W1036 Variable 'Bar' might not have been initialized",
      "Main.pas(30): E2003 Undeclared identifier: 'Baz'",
      "Main.dpr(5): F2063 Could not compile used unit 'Main.pas'"
    ) -join "`r`n"
    $result = Get-DccBuildCount -Output $out
    $result.Hints    | Should -Be 1
    $result.Warnings | Should -Be 2
    $result.Errors   | Should -Be 2
  }

  It 'returns integers, not strings' {
    $result = Get-DccBuildCount -Output "MyUnit.pas(1): H2164 msg and W1002 msg"
    $result.Hints    | Should -BeOfType [int]
    $result.Warnings | Should -BeOfType [int]
    $result.Errors   | Should -BeOfType [int]
  }

  # The exec block that builds the result object cannot run in this suite (no
  # compiler, and the dot-source guard skips it by design), so this asserts the
  # WIRING in source text rather than the value: the field is easy to add to the
  # counter and forget to publish, which would leave every caller reading the
  # absent-property default of 0 for ever.  The end-to-end path is measured
  # downstream instead -- radSecureSocket's harness gate reads this field over a
  # real dcc32 run (its issue #118).
  It 'publishes the hint count on the result object the script emits' {
    $source = Get-Content -LiteralPath (Get-DccBuildScriptPath) -Raw
    $source | Should -Match 'hints\s*=\s*\$counts\.Hints'
    $source | Should -Match 'warnings\s*=\s*\$counts\.Warnings'
  }

}
