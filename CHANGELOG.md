# Changelog

All notable changes to this project will be documented in this file.

---

## [0.4.19] - 2026-12-30

- Fix the limitation recorded in 0.4.18: `Get-CompilerPath` probed the candidate
  bin folders for the compiler EXECUTABLE only, so a compiler sitting in `bin64`
  without its `.cfg` won over a complete exe-plus-`.cfg` pair in `bin`.  DCC reads
  `<name>.cfg` from the directory holding the executable it runs, so the `.cfg`
  beside the other copy is never consulted: on the installed 13 Florence,
  `-Platform Linux64` resolved `bin64\dcclinux64.exe`, which has no `.cfg`, and
  the build died with `F1027 Unit not found: 'System.pas'` while the `bin\` copy
  would have built.  A candidate whose `.cfg` sits beside it now wins
  [#24](https://github.com/continuous-delphi/delphi-dccbuild/issues/24)
- The exe-only probe remains as a FALLBACK, so a missing `.cfg` is never fatal:
  `-NoConfig` builds without one on purpose, and the trimmed portable toolchains
  ship without one.  `-NoConfig` does not change which copy is chosen either --
  it suppresses *reading* the config, not the choice of binary, and keeping
  resolution a pure function of the filesystem is what makes `delphi-inspect`
  report the same folder from the same rule
- New `compilerConfigPath` on the result object: the `.cfg` DCC will auto-load,
  or `$null` when the resolved compiler has none.  A build that silently runs
  without a config is what makes that `F1027` hard to attribute, and `$null`
  there names the cause.  Reported on the result object rather than as a
  warning because `Write-Warning` lands on **stdout** in a redirected child
  process (measured), where it would staple warning text onto the single JSON
  line `-Format json` writes
- Verified against the real toolchains: 13 Florence resolves
  `bin\dcclinux64.exe` for `Linux64` and still `bin64\dcc64.exe` for `Win64`
  (both with their `.cfg`), 12 Athens still resolves `bin64\dcc64.exe`, and the
  trimmed 12 Athens tree falls back to `bin\dccosx64.exe` with
  `compilerConfigPath` null.  A Win32 and a Win64 `.dpr` both compile and run

## [0.4.18] - 2026-12-30

- No functional change.  Records a known limitation found while fixing the
  matching defect in `delphi-inspect`: `Get-CompilerPath` probes the candidate
  bin folders for the compiler EXECUTABLE only, so a compiler present in `bin64`
  without its `.cfg` beside it wins over a complete pair in `bin`.  Measured on
  the installed 13 Florence, `bin64\dcclinux64.exe` ships with no `.cfg` while
  `bin` carries both, so `-Platform Linux64` resolves the one copy that cannot
  read a config and the build fails with `F1027 Unit not found: 'System.pas'`.
  `Win64` is unaffected there -- `bin64` carries `dcc64.exe` and `dcc64.cfg`
  together -- so this is specific to the cross-target compilers.  Workaround
  until it is fixed: pass `-RootDir` plus explicit `-UnitSearchPath` values, or
  `-NoConfig` with the paths supplied, which is what a `.cfg`-less build needs
  anyway
  [#24](https://github.com/continuous-delphi/delphi-dccbuild/issues/24)

## [0.4.17] - 2026-12-29

- Fix 64-bit compiler resolution, which had been wrong on every Delphi version
  before 12 Athens.  `Get-CompilerBinFolder` sent any compiler whose name ends
  in `64` to `bin64`, so `Get-CompilerPath` returned a path that does not exist
  and the build died with `DCC compiler not found: <root>\bin64\dcc64.exe`.
  `bin64` is the **64-bit hosted** toolset, not "where the 64-bit target
  compilers live": only 12 Athens and later ship one, and there it carries
  distinct builds of *both* `dcc32.exe` and `dcc64.exe`.  XE2 through 11
  Alexandria have no `bin64` and keep every compiler in `bin` -- measured across
  all 13 portable toolchains -- so the old logic worked on exactly 1 of the 14
  Win64-capable versions, and only because 12 happens to also ship a `bin`
  copy.  The blast radius was every 64-bit target, not just Win64: `dccosx64`,
  `dcclinux64`, `dccaarm64` and `dcciosarm64` took the same branch, leaving
  older toolchains with no 64-bit support at all
- `Get-CompilerBinFolder` is replaced by `Get-CompilerBinFolders`, which returns
  the folders to *search* in preference order (`bin64` then `bin` for 64-bit
  target compilers, `bin` alone for the rest), plus a new
  `Get-CompilerPathCandidates`.  `Get-CompilerPath` now probes those candidates
  and returns the first that exists, or `$null`.  Resolution is a pure function
  of the filesystem rather than of a version number, because `-RootDir` may
  point at a trimmed toolchain tree carrying no reliable version marker.
  Behavior on 12 and 13 is unchanged: `bin64` is still preferred where it
  exists, so the modern path cannot silently downgrade to the 32-bit hosted
  compiler.  32-bit targets are unaffected -- `dcc32` still resolves from `bin`
  even on 12, where a `bin64\dcc32.exe` also exists
- A compiler missing from *both* locations now exits 3 citing every path it
  tried (`DCC compiler not found for platform Win64. Tried: ...bin64\dcc64.exe;
  ...bin\dcc64.exe`) instead of naming only `bin64`.  The one-sided message is
  what made this read as "this toolchain has no dcc64" -- two downstream
  radNullableTypes tickets had recorded that as a permanent limitation
- Verified against the real portable toolchains: a Win64 `.dpr` now compiles and
  runs under 10.4 Sydney (`bin\dcc64.exe`) and 11 Alexandria (`bin\dcc64.exe`),
  and 12 Athens still resolves `bin64\dcc64.exe`
  [#23](https://github.com/continuous-delphi/delphi-dccbuild/issues/23)

## [0.4.16] - 2026-11-15

- Fix the test suite on Linux, where CI had been red since 0.4.7 (first visible
  on the push that landed 0.4.8 through 0.4.11) without anyone noticing.
  21 tests asserted against Windows path literals, which the path resolution
  added in [#15](https://github.com/continuous-delphi/delphi-dccbuild/issues/15)
  then rewrote on a Linux runner: a drive-letter string such as `C:\Build\bin`
  is *relative* there, so `[IO.Path]::GetFullPath` prepended the runner's
  working directory, and a backslash is a legal filename character, so
  `out\bin` never matched a `/`-joined expectation.  Path fixtures now come
  from two `TestHelpers.ps1` helpers -- `Get-DccTestAbsPath` (host-rooted) and
  `Get-DccTestRelPath` (host separator) -- used for both the fixture and the
  expectation it is compared against.  `source/delphi-dccbuild.ps1` is
  unchanged: its behavior on Windows, the only platform DCC runs on, was never
  wrong
- CI now runs the suite on `windows-latest` as well as `ubuntu-latest`
  (`fail-fast: false`).  25 tests are Windows-only -- the Windows PowerShell 5.1
  compatibility file and the `cmd.exe`-based `Invoke-DccExe` working-directory
  and output-tee contexts -- and had never executed in CI, despite covering the
  `$PWD` + `[Environment]::CurrentDirectory` handling that a mocked suite cannot
  see
- Pin Pester to the 5.x line in both the workflow and `tests/run-tests.ps1`.  A
  bare `-MinimumVersion 5.7.0` had resolved to Pester 6.2.0 on the runner while
  every dev box ran 5.7, so a green local run proved nothing about CI
- Bump `actions/checkout` and `actions/upload-artifact` to v5 (v4 was being
  force-run on Node 24 with a deprecation warning)
  [#22](https://github.com/continuous-delphi/delphi-dccbuild/issues/22)

## [0.4.15] - 2026-11-14

- Add a `hints` count to the result object, taken from `H####` diagnostic codes
  the same locale-robust way `warnings` and `errors` are taken from `W####` and
  `E####`/`F####`.  The three counts are disjoint -- a hint is still folded into
  neither of the others -- so no existing field changes meaning.  It exists
  because a caller that wanted to GATE hints had no number to read and
  re-implemented the pattern: `delphi-msbuild.ps1` publishes no separate hint
  total (msbuild's `N Warning(s)` summary already includes Delphi hints), so a
  repo gating "zero diagnostics" held the same code to different standards
  depending on which engine built it.  The heuristic caveat the bare codes carry
  is now stated for all three patterns rather than only for `W`/`E`/`F`
  [#21](https://github.com/continuous-delphi/delphi-dccbuild/issues/21)

## [0.4.14] - 2026-09-18

- Add `-Linker`, `-LibraryPath`, `-LinkerOption`, `-AllowUndefined`, and
  `-TargetTriple`, modelling the `dcclinux64` LLVM back-end and external-linker
  switches (`--linker`, `--libpath`, `--linker-option`, `--allow-undefined`,
  `--target`).  Previously reachable only through `-ExtraArgs`, which bypasses
  path resolution -- so a relative linker or library path was resolved against
  the project folder the compiler runs from rather than the caller's working
  directory.  `-Linker` and `-LibraryPath` are now resolved like the other path
  parameters.  Relevant to Delphi 13 Update 2, which ships
  `bin64\dcc-ld.lld.exe` (LLD 20.1.8) next to the older `bin64\ld.lld.exe`;
  `dcclinux64` selects the new linker on its own, so no change was needed for
  Linux64 builds to use it
  [#20](https://github.com/continuous-delphi/delphi-dccbuild/issues/20)

## [0.4.12] - 2026-07-21

- Auto-create output directories (`-ExeOutputDir`, `-DcuOutputDir`,
  `-BplOutputDir`, `-DcpOutputDir`, `-BpiOutputDir`) before invoking the
  compiler.  `dcc32` does not create a missing output dir (it fails with an I/O
  error), unlike MSBuild's DCC targets.  Creation is idempotent and anchors
  relative dirs to the caller's original CWD; a creation failure (invalid path,
  permission, or a file in the way) fails fast with new exit code 6
  [#19](https://github.com/continuous-delphi/delphi-dccbuild/issues/19)

## [0.4.11] - 2026-07-21

- Fix `warnings`/`errors` reading 0 on every module-driven DCC build:
  `Invoke-DccExe` under `-ShowOutput` returned `Output = $null` (streamed
  instead of captured), starving `Get-DccBuildCount`, and
  `delphi-powershell-ci`'s `Invoke-BuildPipeline` always passes `-ShowOutput`.
  `Invoke-DccExe` now tees like `delphi-msbuild.ps1`'s `Invoke-MsbuildExe` --
  output is always captured and additionally streamed to the host under
  `-ShowOutput` -- so the counts and the result object's `.output` are
  populated on every path
  [#18](https://github.com/continuous-delphi/delphi-dccbuild/issues/18)

## [0.4.10] - 2026-07-21

- Add integer `warnings` and `errors` fields to the result object, matching
  `delphi-msbuild.ps1` so `delphi-powershell-ci` reports accurate counts for
  DCC builds instead of defaulting them to 0.  dcc32 has no MSBuild-style
  summary block, so the counts are parsed from diagnostic codes (`W####`;
  `E####` plus fatal `F####`, folded into errors; hints `H####` excluded) --
  counting codes rather than localized severity words
  [#17](https://github.com/continuous-delphi/delphi-dccbuild/issues/17)

## [0.4.8] - 2026-07-21

- Add `-OutputFile <path>` (writes the result object as compressed JSON to a
  file) and `-Format object|json` (default `object`), matching
  `delphi-msbuild.ps1` so `delphi-powershell-ci`'s DCCBuild engine can marshal
  the result end-to-end
  [#16](https://github.com/continuous-delphi/delphi-dccbuild/issues/16)

## [0.4.7] - 2026-07-21

- Run the compiler from the project file's folder by default so relative
  `uses ... in '..\..\Unit.pas'`, `{$I ..\defs.inc}`, and `{$R ..\app.res}`
  references resolve as the project author intended (matching the legacy
  `DelphiBuild.bat`).  Add `-WorkingDirectory` to override the default.
  Relative output/search paths are anchored to the caller's original CWD so
  they land where they did before, and the child process CWD is set via
  `[Environment]::CurrentDirectory` so it works on Windows PowerShell 5.1
  [#15](https://github.com/continuous-delphi/delphi-dccbuild/issues/15)

## [0.3.6] - 2026-07-21

- Add `-SkipRsvars` switch that bypasses the `rsvars.bat` requirement and
  sourcing, running the compiler against the caller's pre-set environment;
  unblocks toolchains that predate `rsvars.bat` (Delphi 2/7/2005) and
  caller-managed environments.  The compiler exe is still required
  [#14](https://github.com/continuous-delphi/delphi-dccbuild/issues/14)

## [0.3.4] - 2026-07-21

- Add `-ExtraArgs` escape hatch that appends arbitrary arguments verbatim
  after the modeled switches, for dcc32 options the script does not model
  (e.g. `-$D0`, `-$L-`, `-JL`, `-V*`); array boundaries and order preserved
  [#13](https://github.com/continuous-delphi/delphi-dccbuild/issues/13)

## [0.3.3] - 2026-07-21

- Add resource and package switches: `-ResourcePath` (`-R`), `-BplOutputDir`
  (`-LE`), `-DcpOutputDir` (`-LN`), `-BpiOutputDir` (`-NB`), and `-LinkPackage`
  (`-LU`).  `-LinkPackage` is strictly opt-in so the static-link default keeps
  standalone exes working
  [#12](https://github.com/continuous-delphi/delphi-dccbuild/issues/12)

## [0.3.2] - 2026-07-21

- Add `-NoConfig` switch that passes `--no-config` to DCC so it does not
  auto-load `<RootDir>\bin\dcc32.cfg`; enables reproducible builds on portable
  or trimmed toolchains whose `.cfg` carries stale library paths
  [#11](https://github.com/continuous-delphi/delphi-dccbuild/issues/11)

## [0.3.1] - 2026-04-25

- Add `WinARM64EC` as a valid DCC platform value, mapped to
  `bin64\dccarm64ec.exe`, with focused tests for compiler name, bin folder,
  and compiler path resolution
- Correct the release template to describe `.dpr` projects and
  `delphi-inspect -DetectLatest -BuildSystem DCC`

## [0.3.0] - 2026-03-17

- Ensure `PowerShell 5.1` compatibility for the delphi-dccbuild.ps1 script
  (Tests remain the newer `pwsh`)  
  [#6](https://github.com/continuous-delphi/delphi-dccbuild/issues/6)

## [0.2.0] - 2026-03-16

- Add `-Namespace` parameter to specify unit scope names for unqualified unit
  resolution via the `-NS` flag; required for modern Delphi projects using
  namespaced RTL units (e.g. `System.SysUtils`, `Vcl.Forms`) when building
  outside the IDE without a project `.cfg` file
  [#4](https://github.com/continuous-delphi/delphi-dccbuild/issues/4)

- Add support for passing compiler defines to DCC
  [#2](https://github.com/continuous-delphi/delphi-dccbuild/issues/2)

## [0.1.0] - 2026-03-16

- RC1 release of `delphi-dccbuild.ps1`

---

<br />
<br />

## `delphi-dccbuild` - a developer tool from Continuous Delphi

![continuous-delphi logo](https://continuous-delphi.github.io/assets/logos/continuous-delphi-480x270.png)

https://github.com/continuous-delphi