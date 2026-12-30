# delphi-dccbuild

![delphi-dccbuild logo](https://continuous-delphi.github.io/assets/logos/delphi-dccbuild-480x270.png)

[![Delphi](https://img.shields.io/badge/delphi-red)](https://www.embarcadero.com/products/delphi)
[![CI](https://github.com/continuous-delphi/delphi-dccbuild/actions/workflows/ci.yml/badge.svg)](https://github.com/continuous-delphi/delphi-dccbuild/actions/workflows/ci.yml)
[![GitHub Release](https://img.shields.io/github/v/release/continuous-delphi/delphi-dccbuild?display_name=release)](https://github.com/continuous-delphi/delphi-dccbuild/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Ask DeepWiki](https://deepwiki.com/badge.svg)](https://deepwiki.com/continuous-delphi/delphi-dccbuild)
[![Continuous Delphi](https://img.shields.io/badge/org-continuous--delphi-red)](https://github.com/continuous-delphi)

Quick-start, or enhance your Delphi build automation with a standalone,
MIT-licensed, CI-ready build tool from
[Continuous-Delphi](https://github.com/continuous-delphi) -
designed for automating builds using the DCC command-line compiler.
See [delphi-msbuild](https://github.com/continuous-delphi/delphi-msbuild)
for a similar tool that utilizes MSBuild.

# Overview

`delphi-dccbuild.ps1` builds a Delphi project using the standalone DCC
command-line compiler (`dcc32.exe`, `dcc64.exe`...).  It sources the
Delphi build environment from `rsvars.bat` before invoking the compiler.
This ensures that `$(BDS)`, `$(BDSCOMMONDIR)`, and related environment
variables are set, which is required for projects that reference those
variables in their search paths and for cross-platform targets that
rely on SDK paths configured by the installer.

It is designed to be used standalone by providing the `ProjectFile` path
and the Delphi `RootDir` (and optionally the Platform and Config settings.)

```powershell
delphi-dccbuild.ps1 `
  -ProjectFile .\src\MyApp.dpr `
  -RootDir     'C:\Program Files (x86)\Embarcadero\Studio\23.0' `
  -Platform    Win32 `
  -Config      Release 
```

You can also pipe the output from `delphi-inspect.ps1` to automatically
detect the `RootDir`.

```powershell
delphi-inspect.ps1 -DetectLatest -Platform Win32 -BuildSystem DCC |
    delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr
```

## PowerShell Compatibility

Runs on the widely available Windows PowerShell 5.1 (`powershell.exe`)
and the newer PowerShell 7+ (`pwsh`).

Note: the test suite requires `pwsh`.

# Usage

```powershell
  pwsh delphi-dccbuild.ps1 -ProjectFile <path> [options]
```

------------------------------------------------------------------------

# Parameters

## -ProjectFile

```text
-ProjectFile <path>
```

Path to the `.dpr` project file.  **Required.**

The path is resolved to an absolute path before being passed to the compiler.

## -RootDir

```text
-RootDir <path>
```

The Delphi installation root directory
(e.g. `C:\Program Files (x86)\Embarcadero\Studio\23.0`).

`rsvars.bat` is expected at `<RootDir>\bin\rsvars.bat`.  The compiler
executable is found by probing the installation for the platform's compiler
name:

- 32-bit target compilers: `<RootDir>\bin\dcc32.exe`, `dccosx.exe`, etc.
- 64-bit target compilers (`dcc64.exe`, `dccarm64ec.exe`, `dccosx64.exe`, ...):
  `<RootDir>\bin64\` if present, otherwise `<RootDir>\bin\`.

`bin64` holds a **64-bit hosted** build of the compilers, not "the compilers
that target 64-bit".  Only Delphi 12 Athens and later ship a `bin64` at all;
XE2 through 11 Alexandria keep every compiler in `bin`, including `dcc64.exe`.
Probing both locations means a 64-bit build works on either layout, while 12
and later still use the 64-bit hosted compiler.  If the compiler is in neither
location the script exits 3 and names both paths it tried.

**A copy whose `.cfg` sits beside it wins.**  DCC reads `<name>.cfg` from the
directory holding the executable it runs, so a `.cfg` next to the *other* copy
of the compiler is never consulted.  On the installed 13 Florence,
`bin64\dcclinux64.exe` ships with no `.cfg` while `bin\` has the pair -- so
`-Platform Linux64` resolves `bin\dcclinux64.exe`, the only copy that can read a
config, while `Win64` still resolves `bin64\dcc64.exe` because `bin64` carries
`dcc64.cfg` too.  When no candidate has a `.cfg`, the first candidate that
exists wins anyway: a missing `.cfg` is never fatal, since `-NoConfig` builds
without one on purpose and trimmed toolchains ship without one.  The `.cfg` the
compiler will auto-load is reported as `compilerConfigPath` on the result
object, and is `$null` when the resolved compiler has none -- which is the usual
cause of an `F1027 Unit not found: 'System.pas'` that otherwise looks
inexplicable.

`-NoConfig` does not change which copy is chosen: it suppresses *reading* the
config, not the question of which binary to run, and keeping resolution a pure
function of the filesystem means `delphi-inspect` reports the same folder from
the same rule.

If omitted, `-RootDir` is taken from the `.rootDir` property of a
piped `delphi-inspect` result object.  

Note: An explicit `-RootDir` takes precedence over the piped value.

## -Platform

```text
-Platform <platform>    (default: Win32)
```

The target compilation platform.  Determines which DCC compiler
executable is invoked.

Valid values and their corresponding executables:

| Platform        | Compiler exe    | Searched in |
|-----------------|-----------------|-------------|
| `Win32`         | `dcc32.exe`     | `bin`       |
| `Win64`         | `dcc64.exe`     | `bin64`, then `bin` |
| `WinARM64EC`    | `dccarm64ec.exe` | `bin64`, then `bin` |
| `macOS32`       | `dccosx.exe`    | `bin`       |
| `macOS64`       | `dccosx64.exe`  | `bin64`, then `bin` |
| `macOSARM64`    | `dccosxarm64.exe` | `bin64`, then `bin` |
| `Linux64`       | `dcclinux64.exe`  | `bin64`, then `bin` |
| `iOS32`         | `dcciosarm.exe`   | `bin`     |
| `iOSSimulator32`| `dccios32.exe`    | `bin`     |
| `iOS64`         | `dcciosarm64.exe` | `bin64`, then `bin` |
| `iOSSimulator64`| `dcciossimarm64.exe` | `bin64`, then `bin` |
| `Android32`     | `dccaarm.exe`     | `bin`     |
| `Android64`     | `dccaarm64.exe`   | `bin64`, then `bin` |

Where two locations both hold the executable, the one whose `.cfg` sits beside
it wins; failing that, the first that holds the executable at all -- see
[`-RootDir`](#-rootdir) for why both are searched and why the `.cfg` decides.

## -Config

```text
-Config <value>    (default: Debug)
```

The build configuration name.  Passed to DCC as a conditional define
(`-D<CONFIG>`), uppercased automatically.

Examples: `Debug` becomes `-DDEBUG`; `Release` becomes `-DRELEASE`.

This define is **added** to any existing defines in the project's `.cfg`
file -- it does not replace them.  The `.cfg` file's existing defines
(such as platform symbols set by RAD Studio) are preserved.

Common values are `Debug` and `Release`.  Any string is accepted; the
uppercased value is used as the define symbol.

## -Target

```text
-Target <value>    (default: Build)
```

The compilation mode.

Valid values:

- `Build` -- compile only changed units (default DCC behavior)
- `Rebuild` -- force recompilation of all units (`-B` flag)

Note: `Clean` is not available for DCC builds.  To clean DCC output,
delete the DCU output directory manually before invoking a `Rebuild`.

## -Verbosity

```text
-Verbosity <value>    (default: normal)
```

Controls DCC hint and warning output.

Valid values:

- `normal` -- standard DCC output (hints, warnings, and progress)
- `quiet` -- suppress hints and warnings (`-Q` flag); only errors
  and the final summary line are emitted

## -ExeOutputDir

```text
-ExeOutputDir <path>
```

Output directory for the compiled executable or library.  Passed to DCC
as the `-E<path>` flag.

When omitted, DCC uses the default output location defined in the
project's `.cfg` file.  The result object's `.exeOutputDir` is `$null`
when this parameter is not supplied.

The directory is created if it does not already exist -- see
[Output directory creation](#output-directory-creation) below.

## -DcuOutputDir

```text
-DcuOutputDir <path>
```

Output directory for compiled `.dcu` files.  Passed to DCC as the
`-N0<path>` flag (unit output path, index 0).

When omitted, DCC uses the default DCU location from the project's
`.cfg` file.  The result object's `.dcuOutputDir` is `$null` when this
parameter is not supplied.

## -UnitSearchPath

```text
-UnitSearchPath <path[]>
```

Additional unit search paths appended to the DCC unit path.  Accepts an
array of path strings.  Multiple paths are joined with semicolons and
passed as a single `-U<paths>` argument.

These paths are **appended** to the paths already set in the project's
`.cfg` file -- they do not replace them.

When omitted (or an empty array), no `-U` flag is added.  The result
object's `.unitSearchPath` is `$null` when no paths are supplied.

Example:

```
-UnitSearchPath @('C:\Libs\A', 'C:\Libs\B')
```

## -IncludePath

```text
-IncludePath <path[]>
```

Additional include file search paths.  Accepts an array of path strings.
Multiple paths are joined with semicolons and passed as a single
`-I<paths>` argument.

When omitted (or an empty array), no `-I` flag is added.  The result
object's `.includePath` is `$null` when no paths are supplied.

Example:

```text
-IncludePath @('C:\Inc\Headers')
```

## -Namespace

```text
-Namespace <string[]>
```

Unit scope names (namespace prefixes) the compiler searches when resolving
unqualified unit names.  Accepts an array of scope name strings.  Multiple
names are joined with semicolons and passed as a single `-NS` argument:

```text
-NSSystem;Vcl;Vcl.Imaging
```

This is important for modern Delphi (XE2+) projects that use namespaced RTL
units such as `System.SysUtils` or `Vcl.Forms`.  When building outside the IDE
without the project's `.cfg` file, the compiler cannot resolve `uses Forms`
unless the `Vcl` scope is listed here.

When omitted (or an empty array), no `-NS` argument is added.  The result
object's `.namespace` is `$null` when no names are supplied.

Example:

```powershell
-Namespace @('System', 'Vcl', 'Vcl.Imaging', 'Data')
```

## -Define

```text
-Define <string[]>
```

One or more additional conditional defines to pass to the DCC compiler.  When
at least one value is supplied, the defines are joined with semicolons and
passed as a single `-D` argument:

```text
-DMYFLAG;USE_JEDI_JCL
```

This is appended to the existing config define (e.g. `-DDEBUG`) that the script
always adds for the `-Config` value; it does not replace it.

When no `-Define` values are supplied (the default), no extra `-D` argument is
added beyond the config define.

Examples:

```powershell
# Single define
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir $root -Define CI

# Multiple defines
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir $root `
    -Define MYFLAG, USE_JEDI_JCL

# Via pipeline with defines
delphi-inspect.ps1 -DetectLatest -Platform Win32 -BuildSystem DCC |
    delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -Define CI, MYFLAG
```

## -ResourcePath

```text
-ResourcePath <string[]>
```

Additional resource compiler search paths, passed to DCC via `-R`.  Accepts an
array; multiple entries are joined with semicolons into a single `-R` argument:

```text
-RC:\Res\A;C:\Res\B
```

When omitted (or an empty array), no `-R` argument is added.  The result
object's `.resourcePath` is `$null` when no paths are supplied.

## -BplOutputDir / -DcpOutputDir / -BpiOutputDir

```text
-BplOutputDir <string>
-DcpOutputDir <string>
-BpiOutputDir <string>
```

Output directories for the artifacts produced when building a Delphi package
(`.dpk`):

| Parameter       | DCC flag | Artifact                        |
|-----------------|----------|---------------------------------|
| `-BplOutputDir` | `-LE`    | compiled runtime package `.bpl` |
| `-DcpOutputDir` | `-LN`    | package symbol file `.dcp`      |
| `-BpiOutputDir` | `-NB`    | package import file `.bpi`      |

Each is emitted only when supplied; omitting a parameter omits its flag.  The
result object exposes `.bplOutputDir`, `.dcpOutputDir`, and `.bpiOutputDir`
(each `$null` when not supplied).

## -LinkPackage

```text
-LinkPackage <string[]>
```

Runtime packages to link against, passed to DCC via `-LU`.  Accepts an array;
multiple entries are joined with semicolons into a single `-LU` argument:

```text
-LUrtl;vcl
```

**Strictly opt-in.**  Linking runtime packages makes the output depend on
`rtlNNN.bpl` / `vclNNN.bpl` being present at load time.  When omitted (the
default), the output is statically linked so standalone executables keep
working -- an exe built with `-LUrtl` fails to load with `0xC0000135` when
`rtlNNN.bpl` is not on the target machine.  Only supply `-LinkPackage` when
you intend to deploy the matching `.bpl` files alongside the output.

When omitted (or an empty array), no `-LU` argument is added.  The result
object's `.linkPackage` is `$null` when no packages are supplied.

Example (build a package and consume it):

```powershell
# Build a runtime package, placing outputs in dedicated dirs
delphi-dccbuild.ps1 -ProjectFile .\pkg\MyLib.dpk -RootDir $root `
    -BplOutputDir .\out\bpl -DcpOutputDir .\out\dcp

# Build an exe that links that runtime package (deploy MyLib.bpl with it)
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir $root `
    -UnitSearchPath .\out\dcp -LinkPackage rtl, vcl, MyLib
```

## -Linker / -LibraryPath / -LinkerOption / -AllowUndefined / -TargetTriple

```text
-Linker         <string>
-LibraryPath    <string[]>
-LinkerOption   <string[]>
-AllowUndefined
-TargetTriple   <string>
```

Control the LLVM back-end and the external linker on targets that use one --
`Linux64` above all, whose `dcclinux64` advertises these as `--linker`,
`--libpath`, `--linker-option`, `--allow-undefined`, and `--target`.

| Parameter | DCC switch | Notes |
|-----------|------------|-------|
| `-Linker` | `--linker:<file>` | Linker executable to use instead of the default |
| `-LibraryPath` | `--libpath:<paths>` | Linker library search paths, `;`-joined into one switch |
| `-LinkerOption` | `--linker-option:<string>` | One switch per array element, appended to the linker command line |
| `-AllowUndefined` | `--allow-undefined` | Do not pass `--no-undefined`; allow unresolved symbols |
| `-TargetTriple` | `--target:<triple>` | Target triple for the LLVM back-end |

**You normally do not need `-Linker`.**  Delphi 13 Update 2 ships
`bin64\dcc-ld.lld.exe` (LLD 20.1.8) alongside the older `bin64\ld.lld.exe`, and
`dcclinux64` selects the new one automatically.  Reach for `-Linker` only to pin
a specific linker; use `-LibraryPath` to point at a Linux sysroot.

`-LibraryPath` joins multiple entries with semicolons into a **single**
`--libpath` argument (the compiler splits it into one `-L` per entry), matching
how `-UnitSearchPath` and `-IncludePath` behave:

```text
--libpath:C:\sysroot\lib;C:\sysroot\usr\lib   ->   -L C:\sysroot\lib -L C:\sysroot\usr\lib
```

`-LinkerOption` is the opposite: one `--linker-option` switch is emitted per
array element, and each value is passed through verbatim (an element containing
spaces stays a single argument).

`-Linker` and `-LibraryPath` are **paths**, so relative values are resolved to
absolute against the caller's original working directory before the compiler is
run -- the same rule as `-ExeOutputDir`, `-UnitSearchPath`, and the other path
parameters.  This matters because the compiler runs from the project file's
folder (see `-WorkingDirectory`); without this, `dcclinux64` would resolve a
relative linker or library path against the project folder instead.
`-LinkerOption` and `-TargetTriple` are never path-resolved.

None of these parameters are gated on `-Platform`: the script validates no other
switch/platform pairing either, and other LLVM-backed targets may accept them.

When omitted, no corresponding switch is added, and the matching result-object
properties (`.linker`, `.libraryPath`, `.linkerOption`, `.targetTriple`) are
`$null`.  `.allowUndefined` is a bool reflecting whether the switch was set.

Example (Linux64 against a sysroot, pinning the new LLD linker):

```powershell
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir $root `
    -Platform Linux64 -Config Release `
    -Linker "$root\bin64\dcc-ld.lld.exe" `
    -LibraryPath 'C:\sysroot\lib', 'C:\sysroot\usr\lib' `
    -LinkerOption '--as-needed'
```

## -NoConfig   (switch)

```text
-NoConfig
```

When set, `--no-config` is passed to DCC so it does **not** auto-load
`<RootDir>\bin\dcc32.cfg`.  On portable or trimmed toolchains that `.cfg`
frequently carries stale absolute library paths (or `$(BDS)`-relative paths
captured on another machine), which silently injects wrong or duplicate
`-U` / `-I` entries.  With `-NoConfig`, units and includes resolve only from
the paths this script and its parameters supply.

When not set (default), DCC reads `dcc32.cfg` as usual -- behavior is
unchanged from prior versions.  The result object's `.noConfig` property
reflects whether the switch was set.

Example:

```powershell
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir $root -NoConfig `
    -Namespace System, Vcl -UnitSearchPath 'C:\Libs\A', 'C:\Libs\B'
```

## -ExtraArgs

```text
-ExtraArgs <string[]>
```

An escape hatch for dcc32 switches this script does not model -- for example
the code-gen switches the legacy batch build uses (`-$D0`, `-$L-`, `-$C-`,
`-$Y-`), map-file options, `-JL`, or `-V*`.  Each array element is appended to
the command line **verbatim**: no splitting, re-escaping, or reordering, so an
element that contains spaces stays a single argument.

The extra arguments are placed **after all the modeled switches**.  Because
this script positions the project file first on the command line, "after the
modeled switches" means at the end of the argument list.  Relative order among
the supplied elements is preserved.

When omitted (or an empty array), nothing is added.  The result object's
`.extraArgs` is `$null` when no arguments are supplied.

Example:

```powershell
# Pass code-gen and map-file switches the script does not model
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir $root `
    -ExtraArgs '-$D0', '-$L-', '-$C-', '-$Y-', '-GD'
```

## -SkipRsvars   (switch)

```text
-SkipRsvars
```

By default the script requires `<RootDir>\bin\rsvars.bat` (exit code 3 if
missing) and sources it to set `BDS`, `PATH`, and related variables before
invoking the compiler.  When `-SkipRsvars` is set:

- `rsvars.bat` is **not** required -- its absence no longer fails the build.
- `rsvars.bat` is **never** sourced.
- The compiler runs against the **current process environment**, which the
  caller is expected to have pre-set (and which the script leaves untouched).

This unblocks two scenarios:

- **Toolchains that predate `rsvars.bat`** (Delphi 2 / 7 / 2005) -- these have
  `bin\dcc32.exe` but no `rsvars.bat`, so they could not be built before.
- **Caller-managed environments** -- when a wrapper (e.g. a
  `_SetDelphiBuildPaths.bat`-style script) has already set `BDS` / `PATH` /
  library paths and must not have rsvars mutate them.

The compiler executable is still required (a missing `dcc32.exe` exits 3).
Combine `-SkipRsvars` with `-NoConfig` and explicit `-UnitSearchPath` /
`-IncludePath` for a fully self-contained, reproducible invocation.  The
result object's `.skipRsvars` is `$true` when set, and `.rsvarsPath` is `$null`.

Example (old toolchain, fully explicit environment):

```powershell
# Caller sets BDS / PATH beforehand, then:
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir 'G:\rad-buildfiles-d7' `
    -SkipRsvars -NoConfig -UnitSearchPath 'G:\rad-buildfiles-d7\lib'
```

## -ShowOutput   (switch)

```text
-ShowOutput
```

When set:

- DCC output streams directly to stdout in real time.
- The result object's `.output` property is `$null`.
- On compiler failure, a `Write-Error` message is emitted to stderr.

When not set (default):

- DCC output (stdout and stderr combined) is captured.
- The result object's `.output` property contains the full captured text.
- On compiler failure, no additional stderr message is emitted
  (the captured output already contains the compiler diagnostics).

## -DelphiInstallation (pipeline input)

```text
[psobject] (ValueFromPipeline)
```

Accepts a `pscustomobject` from `delphi-inspect.ps1 -DetectLatest`.
The `.rootDir` property is used as the Delphi installation root when
`-RootDir` is not supplied explicitly.

Note: Any object with a `.rootDir` string property is accepted.

------------------------------------------------------------------------

# Result Object

On success or compiler failure (exit codes 0 and 5), a single
`pscustomobject` is written to the pipeline before the script exits.

| Property         | Type     | Description                                                   |
|------------------|----------|---------------------------------------------------------------|
| `projectFile`    | string   | Absolute path to the project file                             |
| `platform`       | string   | Platform value used (e.g. `Win32`)                            |
| `config`         | string   | Config value used (e.g. `Debug`)                              |
| `target`         | string   | Target used (e.g. `Build`)                                    |
| `rootDir`        | string   | Resolved Delphi installation root                             |
| `rsvarsPath`     | string   | Derived path to `rsvars.bat`; `$null` when `-SkipRsvars`      |
| `compilerPath`   | string   | Full path to the compiler executable                          |
| `compilerConfigPath` | string | The `.cfg` DCC auto-loads (beside `compilerPath`); `$null` when the resolved compiler has none |
| `exeOutputDir`   | string   | Value of `-ExeOutputDir`; `$null` when not supplied           |
| `dcuOutputDir`   | string   | Value of `-DcuOutputDir`; `$null` when not supplied           |
| `unitSearchPath` | string[] | Value of `-UnitSearchPath`; `$null` when not supplied         |
| `includePath`    | string[] | Value of `-IncludePath`; `$null` when not supplied            |
| `exitCode`       | int      | DCC process exit code                                         |
| `success`        | bool     | `$true` when `exitCode` is 0                                  |
| `scriptVersion`  | string   | Version of the `delphi-dccbuild.ps1` script                   |
| `define`         | string[] | Value of `-Define`; empty array when not supplied             |
| `namespace`      | string[] | Value of `-Namespace`; `$null` when not supplied              |
| `resourcePath`   | string[] | Value of `-ResourcePath`; `$null` when not supplied           |
| `bplOutputDir`   | string   | Value of `-BplOutputDir`; `$null` when not supplied           |
| `dcpOutputDir`   | string   | Value of `-DcpOutputDir`; `$null` when not supplied           |
| `bpiOutputDir`   | string   | Value of `-BpiOutputDir`; `$null` when not supplied           |
| `linkPackage`    | string[] | Value of `-LinkPackage`; `$null` when not supplied            |
| `linker`         | string   | Value of `-Linker`; `$null` when not supplied                 |
| `libraryPath`    | string[] | Value of `-LibraryPath`; `$null` when not supplied            |
| `linkerOption`   | string[] | Value of `-LinkerOption`; `$null` when not supplied           |
| `allowUndefined` | bool     | `$true` when `-AllowUndefined` was set                        |
| `targetTriple`   | string   | Value of `-TargetTriple`; `$null` when not supplied           |
| `noConfig`       | bool     | `$true` when `-NoConfig` was set (dcc32.cfg skipped)          |
| `extraArgs`      | string[] | Value of `-ExtraArgs`; `$null` when not supplied              |
| `skipRsvars`     | bool     | `$true` when `-SkipRsvars` was set (rsvars bypassed)          |
| `workingDir`     | string   | Directory the compiler was run from                           |
| `hints`          | int      | Count of `H####` diagnostics in the output                    |
| `warnings`       | int      | Count of `W####` diagnostics in the output                    |
| `errors`         | int      | Count of `E####` plus `F####` diagnostics in the output       |
| `output`         | string   | Captured DCC output; always populated, including under `-ShowOutput` |

Path-valued properties report the value as supplied by the caller; the
absolute form is what is passed to the compiler.

`hints`, `warnings` and `errors` are **disjoint**: a hint is counted as a hint
only and is never folded into `warnings`. That matters when comparing against
`delphi-msbuild.ps1`, which reports no separate hint total -- it reads msbuild's
`N Warning(s)` summary, and for a Delphi project that figure INCLUDES hints (an
unused local reported as `Hint: H2164` is in it). So a caller that wants the
msbuild reading adds `hints` to `warnings`; a caller that wants to gate hints on
their own reads `hints`. Before it existed, such a caller had to re-count them
from `output` itself, which is the duplication
[#21](https://github.com/continuous-delphi/delphi-dccbuild/issues/21) removed.

All three counts come from the diagnostic CODES rather than the severity words
(`Hint:`, `Warning:`), which are localized, so the tally holds under a
non-English toolchain. The trade is that a bare code appearing anywhere in the
text is counted -- a file named `W1035.pas`, or an `H` code quoted inside
another diagnostic's message. For the "equals zero" gates these counts exist to
feed, that direction can fail a clean build but can never pass a dirty one.
`-Verbosity quiet` passes `-Q`, which suppresses hints and warnings, so both
counts drop toward 0 there while `errors` is unaffected.

On errors before the compiler is invoked (exit codes 2, 3, 4, 6) no result
object is emitted.

------------------------------------------------------------------------

# Exit Codes

| Code | Meaning                                                                        |
|------|--------------------------------------------------------------------------------|
| `0`  | Compilation succeeded                                                          |
| `1`  | Unexpected internal error (unhandled exception)                                |
| `2`  | `-ProjectFile` was not supplied                                                |
| `3`  | `rootDir` missing/empty, directory not found, `rsvars.bat` absent, or compiler exe absent |
| `4`  | Project file not found on disk                                                 |
| `5`  | DCC compiler completed but returned a non-zero exit code                       |
| `6`  | A supplied output directory could not be created                              |

------------------------------------------------------------------------

# Output directory creation

Any supplied output directory -- `-ExeOutputDir` (`-E`), `-DcuOutputDir`
(`-N0`), `-BplOutputDir` (`-LE`), `-DcpOutputDir` (`-LN`), and
`-BpiOutputDir` (`-NB`) -- is created before the compiler runs if it does
not already exist.

`dcc32` invoked directly does **not** create a missing output directory --
it fails with an I/O error -- unlike MSBuild's DCC targets, which run a
`MakeDir` task.  `delphi-dccbuild.ps1` fills that gap so a fresh checkout
whose output folders do not exist yet builds without a manual `mkdir`.

Details:

- Creation is **idempotent**: an existing directory is left untouched.
- Only directories for parameters that were actually supplied are created;
  omitting a parameter creates nothing.
- Relative output directories are resolved to absolute against the caller's
  original working directory (the same anchoring used for the compiler
  switches), so they land where the caller expects even though the compiler
  runs from the project folder.
- If a directory cannot be created -- an invalid path, a permission error,
  or a file already occupying the path -- the build **fails fast with exit
  code 6** before the compiler is invoked, and no result object is emitted.
  The error names the directory that could not be created.

------------------------------------------------------------------------

## Example 1) Normal -- pipe from delphi-inspect and build

Discover the latest ready DCC installation and pipe it into a build:

```powershell
$result = delphi-inspect.ps1 -DetectLatest -Platform Win32 -BuildSystem DCC |
              delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr

$result.success      # $true
$result.exitCode     # 0
$result.platform     # Win32
$result.config       # Debug
$result.rootDir      # C:\Program Files (x86)\Embarcadero\Studio\23.0
$result.rsvarsPath   # C:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat
$result.compilerPath # C:\Program Files (x86)\Embarcadero\Studio\23.0\bin\dcc32.exe
```

The captured DCC output is available in `$result.output` for
post-processing or logging.

## Example 2) Normal -- explicit root dir, Release config, Rebuild

Build without inspect, targeting a specific installation and rebuilding
all units:

```powershell
$result = delphi-dccbuild.ps1 `
              -ProjectFile .\src\MyApp.dpr `
              -RootDir     'C:\Program Files (x86)\Embarcadero\Studio\23.0' `
              -Platform    Win32 `
              -Config      Release `
              -Target      Rebuild
```

The resulting command passed to `dcc32.exe` is:

```bash
dcc32.exe "C:\Work\src\MyApp.dpr" -B -DRELEASE
```

## Example 3) Normal -- Win64 build

Select the 64-bit compiler by setting `-Platform Win64`.  The script finds
`dcc64.exe` wherever the installation keeps it -- `bin64` on Delphi 12 Athens
and later, `bin` on XE2 through 11 Alexandria:

```powershell
delphi-inspect.ps1 -DetectLatest -Platform Win64 -BuildSystem DCC |
    delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -Platform Win64

$result.compilerPath # C:\...\Studio\23.0\bin64\dcc64.exe
```

The resolved path is reported on the result object, so a build against an older
toolchain shows where the compiler was actually found:

```powershell
$result = delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -Platform Win64 `
              -RootDir 'G:\toolchains\10.4-Sydney'

$result.compilerPath # G:\toolchains\10.4-Sydney\bin\dcc64.exe
```

## Example 4) Normal -- stream output to console

Use `-ShowOutput` when you want compiler output visible in real time:

```powershell
delphi-inspect.ps1 -DetectLatest -Platform Win32 -BuildSystem DCC |
    delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -ShowOutput -Verbosity quiet
```

Hints and warnings are suppressed (`-Q`); errors and the final build
summary appear on stdout as they are emitted by the compiler.

## Example 5) Normal -- feed result into a downstream step

The result object is always written to the pipeline before exit, so
downstream steps can branch on the build outcome:

```powershell
$buildResult = delphi-inspect.ps1 -DetectLatest -Platform Win32 -BuildSystem DCC |
                    delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr

if ($buildResult.success) {
    # run tests, package, deploy, etc.
}
```

## Example 6) Error -- no Delphi installation supplied (exit 3)

Running without a piped object or `-RootDir`:

```powershell
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr

# stderr: No Delphi root dir supplied. Provide -RootDir or pipe a
#         delphi-inspect result object.
# exit code: 3
# no result object emitted
```

The same exit code (3) is returned if `-RootDir` is supplied but the
directory does not exist, or if the expected compiler executable is
absent under the root:

```powershell
delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir C:\Missing\Path

# stderr: Delphi root dir not found on disk: C:\Missing\Path
# exit code: 3

delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr -RootDir C:\SomeDir -Platform Win32

# stderr: rsvars.bat not found: C:\SomeDir\bin\rsvars.bat
# exit code: 3
```

When `rsvars.bat` is present but the compiler executable is absent, the
error identifies the missing compiler:

```powershell
# stderr: DCC compiler not found: C:\SomeDir\bin\dcc32.exe
# exit code: 3
```

## Example 7) Error -- project file not found (exit 4)

```powershell
delphi-inspect.ps1 -DetectLatest -Platform Win32 -BuildSystem DCC |
    delphi-dccbuild.ps1 -ProjectFile .\src\Typo.dpr

# stderr: Project file not found: C:\Work\src\Typo.dpr
# exit code: 4
# no result object emitted
```

## Example 8) Error -- compiler failure (exit 5)

When DCC runs but returns a non-zero exit code (syntax errors, missing
units, etc.), the result object **is** emitted with `success = $false`
before the script exits:

```powershell
$result = delphi-inspect.ps1 -DetectLatest -Platform Win32 -BuildSystem DCC |
              delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr

# exit code: 5
$result.success    # $false
$result.exitCode   # 1 (DCC uses exit 1 for fatal errors)
$result.output     # captured DCC output containing error lines
```

Common DCC error messages in `$result.output`:

- `Fatal: F1027 Unit not found: 'System.pas'` -- library paths in the
  `.cfg` file are missing or stale
- `Fatal: F2613 Unit 'SomeUnit' not found` -- a unit referenced by the
  project is not on the unit search path
- `[DCC Fatal Error] E2010 Incompatible types` -- a source-level
  compilation error

When `-ShowOutput` is used, compiler output has already streamed to
console and `$result.output` is `$null`; a `Write-Error` message is
emitted to stderr instead.

------------------------------------------------------------------------

# Environment Setup and Library Paths

This script sources `rsvars.bat` before invoking the compiler.
This populates the following environment variables in the current
PowerShell process:

- `BDS` -- Delphi installation root; referenced as `$(BDS)` in some
  project `.cfg` files and third-party component search paths
- `BDSCOMMONDIR` -- shared data directory; used by cross-platform
  targets and some component packages
- `BDSBIN` -- Delphi bin directory
- `FrameworkDir` / `FrameworkVersion` -- .NET Framework paths
- `PATH` -- prepended with Delphi bin paths

DCC then reads library paths from two additional sources automatically:

1. The **global per-platform `.cfg` file** in its own `bin` or `bin64`
   directory (e.g. `<RootDir>\bin\dcc32.cfg`).  This file is created
   and maintained by the RAD Studio installer.  It contains the RTL,
   VCL, and other standard unit paths for the platform, typically as
   absolute paths.

2. The **project-local `.cfg` file** in the same directory as the `.dpr`
   file (e.g. `src\MyApp.cfg`).  This file is generated by the IDE and
   contains project-specific unit paths, output directories, and defines.
   Some entries may reference `$(BDS)` or `$(BDSCOMMONDIR)`, which is
   why sourcing `rsvars.bat` matters even for DCC builds.

`delphi-inspect.ps1 -DetectLatest -BuildSystem DCC` checks that both
the compiler executable and its `.cfg` file are present before reporting
`readiness: ready`.  If the global `.cfg` is absent, the build will
fail with `F1027 Unit not found: 'System.pas'`.

------------------------------------------------------------------------

# Comparison with delphi-msbuild.ps1

| Aspect               | delphi-dccbuild.ps1          | delphi-msbuild.ps1              |
|----------------------|------------------------------|---------------------------------|
| Project file type    | `.dpr`                       | `.dproj`                        |
| Build system         | `dcc*.exe`                   | `msbuild.exe`                   |
| Environment setup    | Sources `rsvars.bat` (or `-SkipRsvars`) | Sources `rsvars.bat`  |
| Config parameter     | Added as define (`-DDEBUG`)  | Passed as `/p:Config=Debug`     |
| Target: Rebuild      | `-B` flag                    | `/t:Rebuild`                    |
| Target: Clean        | Not available                | `/t:Clean`                      |
| Verbosity options    | `quiet`, `normal`            | `quiet` through `diagnostic`    |
| Result `rsvarsPath`  | Present                      | Present                         |
| Result `compilerPath`| Present                      | Not present                     |
| Result `compilerConfigPath` | Present (`$null` when the compiler has no `.cfg`) | Not present |
| Result `hints`       | Present (`H####` codes)      | Not present -- hints are inside `N Warning(s)` |
| Inspect -BuildSystem | `DCC`                        | `MSBuild`                       |

Both scripts use the same `-RootDir` parameter and accept the same
pipeline object shape (`.rootDir` property), so the same
`delphi-inspect.ps1 -DetectLatest` result object works with either.

------------------------------------------------------------------------

# Relationship to delphi-inspect.ps1

Use `delphi-inspect.ps1 -DetectLatest -BuildSystem DCC` to locate the
latest ready DCC installation and pipe the result directly:

```powershell
$install = delphi-inspect.ps1 -DetectLatest -Platform Win32 -BuildSystem DCC
$install | delphi-dccbuild.ps1 -ProjectFile .\src\MyApp.dpr
```

The `delphi-inspect.ps1` readiness check for DCC verifies that the
compiler executable and its `.cfg` file both exist.  If the install
reports `readiness: ready`, the compiler is expected to be functional
for basic builds.  Library path issues inside the `.cfg` (stale paths,
missing packages) are not detected by the readiness check and will only
surface as DCC errors at build time.

## Maturity

This repository is currently `incubator`. Both implementations are under active development.
It will graduate to `stable` once:

- At least one downstream consumer exists.

Until graduation, breaking changes may occur

![continuous-delphi logo](https://continuous-delphi.github.io/assets/logos/continuous-delphi-480x270.png)

## Part of the Continuous Delphi Organization

This repository follows the Continuous Delphi organization taxonomy. See
[cd-meta-org](https://github.com/continuous-delphi/cd-meta-org) for navigation and governance.

- `docs/org-taxonomy.md` -- naming and tagging conventions
- `docs/versioning-policy.md` -- release and versioning rules
- `docs/repo-lifecycle.md` -- lifecycle states and graduation criteria
