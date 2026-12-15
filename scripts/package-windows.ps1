[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Client', 'Server')][string]$Component,
    [Parameter(Mandatory)][string]$BuildDirectory,
    [Parameter(Mandatory)][string]$QtSdk,
    [Parameter(Mandatory)][string]$Destination
)
$ErrorActionPreference = 'Stop'
$build = (Resolve-Path -LiteralPath $BuildDirectory).Path
$qt = (Resolve-Path -LiteralPath $QtSdk).Path
$repo = Split-Path -Parent $PSScriptRoot
$dumpbin = Get-Command dumpbin.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1 -ExpandProperty Source
$cache = Join-Path $build 'CMakeCache.txt'
if (-not (Select-String -LiteralPath $cache -Pattern '^CMAKE_BUILD_TYPE:[^=]+=Release$' -Quiet) -or
    -not (Select-String -LiteralPath $cache -Pattern '^VCPKG_TARGET_TRIPLET:[^=]+=x64-windows$' -Quiet)) {
    throw 'Package from a Windows Release preset with vcpkg x64-windows.'
}
$redist = Join-Path $env:VCToolsRedistDir 'x64/Microsoft.VC143.CRT'
if (-not (Test-Path -LiteralPath $redist)) {
    throw 'The Visual Studio 2022 x64 redistributable files are required. Run from its developer environment.'
}
$destinationPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
if (Test-Path -LiteralPath $destinationPath) { throw "Use an empty staging location. Already exists: $destinationPath" }

if ($Component -eq 'Client') {
    $exe = 'meChatClient.exe'
    $bin = $destinationPath
    $qtCore = 'Qt6Core.dll'
} else {
    $exe = 'meChatServer.exe'
    $bin = Join-Path $destinationPath 'bin'
    $qtCore = 'Qt5Core.dll'
    New-Item -ItemType Directory -Force (Join-Path $destinationPath 'sql/sqlite') | Out-Null
    Copy-Item (Join-Path $repo 'meChatServer/schema.sql') $destinationPath
}
New-Item -ItemType Directory -Force (Join-Path $bin 'images/avatar') | Out-Null
Copy-Item (Join-Path $build "bin/$exe") $bin
Copy-Item (Join-Path $redist '*.dll') $bin
$pluginFolders = @('platforms', 'sqldrivers')
foreach ($entry in @('platforms/qwindows.dll', 'sqldrivers/qsqlite.dll')) {
    $target = Join-Path $bin $entry
    New-Item -ItemType Directory -Force (Split-Path -Parent $target) | Out-Null
    Copy-Item (Join-Path $qt "plugins/$entry") $target
}
# Qt SVG and other format plugins are optional in an SDK. Deploy the available
# Release plugins used by the desktop application.
if ($Component -eq 'Client') {
    foreach ($name in @('qgif.dll', 'qico.dll', 'qjpeg.dll', 'qsvg.dll')) {
        $plugin = Join-Path $qt "plugins/imageformats/$name"
        if (Test-Path -LiteralPath $plugin) {
            $formats = Join-Path $bin 'imageformats'
            New-Item -ItemType Directory -Force $formats | Out-Null
            Copy-Item -LiteralPath $plugin -Destination $formats
        }
    }
    if (Test-Path (Join-Path $bin 'imageformats')) { $pluginFolders += 'imageformats' }
}
Set-Content -LiteralPath (Join-Path $bin 'qt.conf') -Encoding ascii -Value @('[Paths]', 'Plugins=.')
$plugins = foreach ($folder in $pluginFolders) {
    Get-ChildItem -LiteralPath (Join-Path $bin $folder) -Filter '*.dll' | ForEach-Object FullName
}
function ConvertTo-CMakePath([string]$Path) { $Path.Replace('\', '/') }
$pluginPaths = ($plugins | ForEach-Object { ConvertTo-CMakePath $_ }) -join ';'
& cmake "-DMECHAT_EXECUTABLE=$(ConvertTo-CMakePath (Join-Path $bin $exe))" `
    "-DMECHAT_PLUGINS=$pluginPaths" "-DMECHAT_DESTINATION=$(ConvertTo-CMakePath $bin)" `
    "-DMECHAT_QT_BIN=$(ConvertTo-CMakePath (Join-Path $qt 'bin'))" `
    "-DMECHAT_BUILD_BIN=$(ConvertTo-CMakePath (Join-Path $build 'bin'))" `
    "-DMECHAT_DUMPBIN=$(ConvertTo-CMakePath $dumpbin)" `
    -P (Join-Path $repo 'cmake/PackageWindowsRuntime.cmake')
if ($LASTEXITCODE -ne 0) { throw "Windows dependency packaging failed ($LASTEXITCODE)." }
foreach ($library in @($qtCore, 'vcruntime140.dll', 'msvcp140.dll')) {
    if (-not (Test-Path (Join-Path $bin $library))) { throw "Missing staged library: $library" }
}
if (-not (Get-ChildItem -LiteralPath $bin -Filter '*protobuf*.dll')) { throw 'Missing staged Protobuf runtime.' }
