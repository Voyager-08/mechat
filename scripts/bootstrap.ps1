[CmdletBinding()]
param(
    [ValidateSet('Client', 'Server')][string]$Component = 'Client',
    [ValidateSet('Debug', 'Release')][string]$Config = 'Debug',
    [string]$QtSdk,
    [string]$ClionHome = $env:CLION_HOME,
    [string]$VcpkgRoot,
    [string]$WorkingDirectory,
    [switch]$Configure,
    [switch]$Build,
    [switch]$Test,
    [switch]$Fresh,
    [switch]$Run,
    [switch]$NoAutoBootstrap,
    [switch]$CleanFirst
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$componentName = $Component.ToLowerInvariant()
$preset = "windows-$componentName-$($Config.ToLowerInvariant())"
$qtPackage = if ($Component -eq 'Client') { 'Qt6' } else { 'Qt5' }
$qtVariable = "${qtPackage}_ROOT"

if ($env:OS -ne 'Windows_NT') { throw 'Use scripts/bootstrap.sh on Linux.' }

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
if (-not (Test-Path -LiteralPath $vswhere)) {
    throw 'Install Visual Studio 2022 or Build Tools with the Desktop development with C++ workload.'
}
$vsPath = & $vswhere -latest -products '*' -version '[17.0,18.0)' `
    -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath |
    Select-Object -First 1
if (-not $vsPath) {
    throw 'Visual Studio 2022 x64 C++ tools were not found. Install the v143 toolset and a Windows SDK.'
}
Import-Module (Join-Path $vsPath 'Common7/Tools/Microsoft.VisualStudio.DevShell.dll')
Enter-VsDevShell -VsInstallPath $vsPath -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64'
if (-not $env:WindowsSdkDir -or -not $env:WindowsSDKVersion -or
    -not (Test-Path (Join-Path $env:WindowsSdkDir "Include/$($env:WindowsSDKVersion)/um/Windows.h"))) {
    throw 'Install a Windows 10 or Windows 11 SDK using Visual Studio Installer.'
}
$env:VCPKG_VISUAL_STUDIO_PATH = $vsPath
# Use one CLion installation for both tools, even when Qt is earlier on PATH.
if (-not $ClionHome) {
    $running = Get-Process -Name clion64 -ErrorAction SilentlyContinue |
        Where-Object Path | Select-Object -First 1
    if ($running) { $ClionHome = Split-Path (Split-Path $running.Path) }
}
if (-not $ClionHome) {
    $ClionHome = Get-ChildItem (Join-Path $env:ProgramFiles 'JetBrains') -Directory -Filter 'CLion*' -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'bin/clion64.exe') } |
        Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $ClionHome) { throw 'Set CLION_HOME or pass -ClionHome with the CLion installation directory.' }
$cmake = Join-Path $ClionHome 'bin/cmake/win/x64/bin/cmake.exe'
$ctest = Join-Path (Split-Path $cmake) 'ctest.exe'
$ninja = Join-Path $ClionHome 'bin/ninja/win/x64/ninja.exe'
foreach ($tool in @($cmake, $ninja)) {
    if (-not (Test-Path -LiteralPath $tool)) { throw "Missing bundled tool $tool. Check -ClionHome." }
    $version = & $tool --version | Select-Object -First 1
    Write-Host "$tool = $version"
}
if (-not $VcpkgRoot) { $VcpkgRoot = Join-Path $repo '.deps/vcpkg' }
$env:VCPKG_ROOT = [IO.Path]::GetFullPath($VcpkgRoot)
if (-not $QtSdk) { $QtSdk = [Environment]::GetEnvironmentVariable($qtVariable) }
if (-not $QtSdk -and $Component -eq 'Client') {
    $candidate = Join-Path $env:SystemDrive 'Qt/6.12.1/msvc2022_64'
    if (Test-Path $candidate) { $QtSdk = $candidate }
}
if (-not $QtSdk) {
    throw "Set $qtVariable or pass -QtSdk to the MSVC x64 kit. The client requires Qt 6.12.1; the server requires Qt 5."
}
$QtSdk = (Resolve-Path -LiteralPath $QtSdk).Path
$qtBin = Join-Path $QtSdk 'bin'
$qtMajor = if ($Component -eq 'Client') { 6 } else { 5 }
foreach ($required in @("lib/cmake/$qtPackage/${qtPackage}Config.cmake",
                         "lib/Qt${qtMajor}Core.lib", "lib/Qt${qtMajor}Cored.lib",
                         'plugins/sqldrivers/qsqlite.dll', 'plugins/sqldrivers/qsqlited.dll')) {
    if (-not (Test-Path (Join-Path $QtSdk $required))) { throw "Incomplete MSVC Qt SDK at $QtSdk. Missing $required." }
}
if ($Component -eq 'Client') {
    $qtVersion = & (Join-Path $qtBin 'qmake.exe') -query QT_VERSION
    if ($LASTEXITCODE -ne 0 -or $qtVersion -ne '6.12.1') { throw "Qt 6.12.1 is required. Found $qtVersion." }
}
$env:PATH = "$(Split-Path $cmake);$(Split-Path $ninja);$qtBin;$env:PATH"
foreach ($name in @('git', 'cmake', 'ninja', 'cl.exe', 'dumpbin.exe')) {
    $command = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $command) { throw "Could not locate $name in the current developer environment." }
    Write-Host "$name = $($command.Source)"
}
Write-Host "Windows SDK = $($env:WindowsSDKVersion), $qtPackage = $QtSdk, vcpkg = $env:VCPKG_ROOT"

$buildDir = Join-Path $repo "build/msvc2022/$preset"
$cmakeOptions = @("-D$qtVariable=$QtSdk", "-DCMAKE_MAKE_PROGRAM:FILEPATH=$ninja", "-DVCPKG_ROOT:PATH=$env:VCPKG_ROOT")
if ($NoAutoBootstrap) { $cmakeOptions += '-DMECHAT_VCPKG_AUTO_BOOTSTRAP=OFF' }
if ($Fresh) { $cmakeOptions += '--fresh' }
if ($Test) { $cmakeOptions += '-DMECHAT_BUILD_TESTS=ON' }

Push-Location $repo
try {
    if ($Configure -or $Build -or $Test -or $Run -or $Fresh) {
        & $cmake --preset $preset -B $buildDir @cmakeOptions
        if ($LASTEXITCODE -ne 0) { throw "CMake configure exited with $LASTEXITCODE" }
    }
    if ($Build -or $Test -or $Run) {
        $buildOptions = @()
        if ($CleanFirst) { $buildOptions += '--clean-first' }
        & $cmake --build $buildDir @buildOptions
        if ($LASTEXITCODE -ne 0) { throw "CMake build exited with $LASTEXITCODE" }
    }
    if ($Test) {
        & $ctest --preset $preset
        if ($LASTEXITCODE -ne 0) { throw "Tests failed with exit code $LASTEXITCODE" }
    }
    if ($Run) {
        $bin = Join-Path $buildDir 'bin'
        $exe = if ($Component -eq 'Client') { 'meChatClient.exe' } else { 'meChatServer.exe' }
        if (-not $WorkingDirectory) { $WorkingDirectory = $bin }
        if ($Component -eq 'Server' -and -not (Test-Path (Join-Path $WorkingDirectory '../sql/sqlite/mechat.sqlite'))) {
            throw 'Initialize the server SQLite database with meChatServer/schema.sql. See README.md.'
        }
        Push-Location $WorkingDirectory
        try {
            & (Join-Path $bin $exe)
            if ($LASTEXITCODE -ne 0) { throw "$exe exited with $LASTEXITCODE" }
        } finally { Pop-Location }
    }
} finally { Pop-Location }
