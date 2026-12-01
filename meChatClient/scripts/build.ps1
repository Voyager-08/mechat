<#
.SYNOPSIS
    meChatClient（Windows / Qt 6）环境检测 / 构建 / 运行脚本。

.DESCRIPTION
    自动从环境变量（QTDIR / PROTOBUF_ROOT / VCPKG_ROOT）或常见安装位置定位 Qt、CMake、
    Ninja、MinGW 与 Protobuf，然后完成 CMake 配置、编译、windeployqt 部署与运行。
    换机器后只需安装 Qt 6 与 Protobuf，工程内不需要改任何路径。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/build.ps1 -ListEnv
    只检测并打印工具链路径，不做任何修改。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/build.ps1 -Setup
    把检测到的 QTDIR / PROTOBUF_ROOT / MECHAT_GDB 及工具目录写入当前用户环境变量。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/build.ps1
    以 Release 编译客户端并执行 windeployqt。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/build.ps1 -Config Debug -Run
    以 Debug 编译并在 meChatClient 目录下运行。
#>
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')]
    [string]$Config = 'Release',
    [switch]$Clean,      # 先删除 build 目录再配置
    [switch]$Run,        # 编译完成后直接运行
    [switch]$NoDeploy,   # 跳过 windeployqt
    [switch]$Setup,      # 写入用户级环境变量
    [switch]$ListEnv     # 仅打印检测结果
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$srcDir = $projectRoot
$buildDir = Join-Path $projectRoot 'build'

function Write-Step([string]$msg) { Write-Host ">>> $msg" -ForegroundColor Cyan }
function Write-Hint([string]$msg) { Write-Host "    $msg" -ForegroundColor DarkGray }
function Fail([string]$msg) { Write-Host "!!! $msg" -ForegroundColor Red; exit 1 }

function Find-ViaGlob([string[]]$Patterns) {
    foreach ($pattern in $Patterns) {
        if ([string]::IsNullOrWhiteSpace($pattern)) { continue }
        $item = Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue |
                Where-Object { -not $_.PSIsContainer } |
                Select-Object -First 1
        if ($item) { return $item.FullName }
    }
    return $null
}

function Resolve-QtKit {
    if ($env:QTDIR -and (Test-Path (Join-Path $env:QTDIR 'bin'))) {
        return (Resolve-Path $env:QTDIR).Path
    }
    $kits = @()
    foreach ($root in @('C:\Qt', 'D:\Qt', 'E:\Qt')) {
        if (-not (Test-Path $root)) { continue }
        $versions = Get-ChildItem -Path $root -Directory -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -match '^\d+\.\d+' }
        foreach ($versionDir in $versions) {
            $kits += Get-ChildItem -Path $versionDir.FullName -Directory -ErrorAction SilentlyContinue |
                     Where-Object { $_.Name -match '^(mingw|msvc|winrt)' -and (Test-Path (Join-Path $_.FullName 'bin')) }
        }
    }
    if ($kits.Count -eq 0) { return $null }

    $sorted = $kits | Sort-Object -Property `
        @{ Expression = { if ($_.Name -match '^mingw') { 0 } else { 1 } } },
        @{ Expression = { try { [version]$_.Parent.Name } catch { [version]'0.0' } }; Descending = $true }
    return ($sorted | Select-Object -First 1).FullName
}

function Resolve-MingwBin([string]$QtKit) {
    $gxx = (Get-Command g++.exe -ErrorAction SilentlyContinue)
    if ($gxx) { return (Split-Path $gxx.Source -Parent) }

    $patterns = @('C:\Qt\Tools\mingw*\bin\g++.exe')
    if ($QtKit) { $patterns += (Join-Path (Split-Path $QtKit -Parent) '..\Tools\mingw*\bin\g++.exe') }
    $path = Find-ViaGlob $patterns
    if ($path) { return (Split-Path $path -Parent) }
    return $null
}

function Resolve-ProtobufRoot {
    $candidates = @($env:PROTOBUF_ROOT, 'C:\deps\protobuf',
                    'C:\Program Files\protobuf', 'C:\Program Files (x86)\protobuf',
                    'C:\libs\protobuf')
    if ($env:VCPKG_ROOT) { $candidates += (Join-Path $env:VCPKG_ROOT 'installed\x64-windows') }
    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        if (Test-Path (Join-Path $candidate 'include\google\protobuf')) { return $candidate }
    }
    return $null
}

# ===================== 定位工具链 =====================
Write-Step "定位工具链"

$qt = Resolve-QtKit

$cmakeCmd = Get-Command cmake.exe -ErrorAction SilentlyContinue
if ($cmakeCmd) {
    $cmake = $cmakeCmd.Source
} else {
    $cmake = Find-ViaGlob @('C:\Qt\Tools\CMake_64\bin\cmake.exe', 'C:\Qt\Tools\CMake*\bin\cmake.exe')
}

$ninjaCmd = Get-Command ninja.exe -ErrorAction SilentlyContinue
if ($ninjaCmd) {
    $ninja = $ninjaCmd.Source
} else {
    $ninja = Find-ViaGlob @('C:\Qt\Tools\Ninja\ninja.exe')
}

$mingw = Resolve-MingwBin -QtKit $qt
$protobuf = Resolve-ProtobufRoot
$gdb = if ($mingw) { Join-Path $mingw 'gdb.exe' } else { $null }
if ($gdb -and -not (Test-Path $gdb)) { $gdb = $null }

Write-Host ""
Write-Host ("  Qt        : " + $(if ($qt) { $qt } else { '未找到' }))
Write-Host ("  CMake     : " + $(if ($cmake) { $cmake } else { '未找到' }))
Write-Host ("  Ninja     : " + $(if ($ninja) { $ninja } else { '未找到（将回退 MinGW Makefiles）' }))
Write-Host ("  MinGW     : " + $(if ($mingw) { $mingw } else { '未找到' }))
Write-Host ("  GDB       : " + $(if ($gdb) { $gdb } else { '未找到（不影响编译，仅影响调试）' }))
Write-Host ("  Protobuf  : " + $(if ($protobuf) { $protobuf } else { '未找到' }))
Write-Host ""

if ($ListEnv) { exit 0 }

# ===================== 写入用户环境变量 =====================
if ($Setup) {
    Write-Step "写入用户级环境变量"

    $pathEntries = @()
    if ($qt) { $pathEntries += (Join-Path $qt 'bin'); [Environment]::SetEnvironmentVariable('QTDIR', $qt, 'User') }
    if ($protobuf) { [Environment]::SetEnvironmentVariable('PROTOBUF_ROOT', $protobuf, 'User') }
    if ($gdb) { [Environment]::SetEnvironmentVariable('MECHAT_GDB', $gdb, 'User') }
    if ($mingw) { $pathEntries += $mingw }
    if ($cmake) { $pathEntries += (Split-Path $cmake -Parent) }
    if ($ninja) { $pathEntries += (Split-Path $ninja -Parent) }

    if ($pathEntries.Count -gt 0) {
        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        $segments = @()
        if ($userPath) { $segments = $userPath -split ';' | Where-Object { $_ } }
        foreach ($entry in $pathEntries) {
            if ($segments -notcontains $entry) { $segments += $entry }
        }
        [Environment]::SetEnvironmentVariable('Path', ($segments -join ';'), 'User')
        Write-Hint ("已追加到用户 Path：" + ($pathEntries -join '; '))
    }
    Write-Hint "请重新打开 Trae / 终端后生效。"
    Write-Host ""
}

# ===================== 依赖校验 =====================
if (-not $qt) {
    Fail @"
未找到 Qt 6。请安装 Qt 6（Core / Widgets / Sql / Network），然后执行：
    powershell -ExecutionPolicy Bypass -File scripts/build.ps1 -Setup
或手动设置：setx QTDIR "C:\Qt\6.12.1\mingw_64"
"@
}
if (-not $cmake) {
    Fail "未找到 CMake。安装方式：winget install --id Kitware.CMake -e"
}
if (-not $protobuf) {
    Fail @"
未找到 Protobuf（需要 protoc 与 libprotobuf）。
可选安装方式（任选其一）：
  winget install --id Google.Protobuf -e    # 安装后 setx PROTOBUF_ROOT <安装目录>
  vcpkg install protobuf:x64-mingw-dynamic  # 安装后 setx VCPKG_ROOT <vcpkg 目录>
  scoop install protobuf
也可下载 Protobuf 源码编译安装后设置 PROTOBUF_ROOT 指向安装目录。
"@
}

# ===================== 组装构建命令 =====================
# 让当前进程能直接找到编译器 / Qt 运行库 / protoc
$toolPath = @()
if ($mingw) { $toolPath += $mingw }
$toolPath += (Join-Path $qt 'bin')
if ($protobuf) { $toolPath += (Join-Path $protobuf 'bin') }
if ($cmake) { $toolPath += (Split-Path $cmake -Parent) }
if ($ninja) { $toolPath += (Split-Path $ninja -Parent) }
$env:PATH = ($toolPath -join ';') + ';' + $env:PATH

$prefixPath = $qt
if ($protobuf) { $prefixPath = "$qt;$protobuf" }

if ($Clean -and (Test-Path $buildDir)) {
    Write-Step "清理 $buildDir"
    Remove-Item -Path $buildDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null

$configureArgs = @(
    '-S', $srcDir,
    '-B', $buildDir,
    "-DCMAKE_BUILD_TYPE=$Config",
    "-DCMAKE_PREFIX_PATH=$prefixPath",
    '-DCMAKE_EXPORT_COMPILE_COMMANDS=ON'
)
if ($ninja) {
    $configureArgs += @('-G', 'Ninja', "-DCMAKE_MAKE_PROGRAM=$ninja")
} else {
    $configureArgs += @('-G', 'MinGW Makefiles')
}
if ($mingw) {
    $configureArgs += @(
        "-DCMAKE_C_COMPILER=$(Join-Path $mingw 'gcc.exe')",
        "-DCMAKE_CXX_COMPILER=$(Join-Path $mingw 'g++.exe')"
    )
}

# ===================== 配置 + 编译 =====================
Write-Step "CMake 配置（meChatClient / $Config）"
& $cmake @configureArgs
if ($LASTEXITCODE -ne 0) { Fail "CMake 配置失败（退出码 $LASTEXITCODE）" }

Write-Step "编译"
& $cmake --build $buildDir --config $Config
if ($LASTEXITCODE -ne 0) { Fail "编译失败（退出码 $LASTEXITCODE）" }

$exe = Join-Path $buildDir 'bin\meChatClient.exe'
Write-Host ""
Write-Host ">>> 编译成功：$exe" -ForegroundColor Green

# ===================== 部署运行库 =====================
if (-not $NoDeploy) {
    $windeployqt = Join-Path $qt 'bin\windeployqt.exe'
    if (Test-Path $windeployqt) {
        Write-Step "windeployqt 部署 Qt 运行库（含 SQLite 驱动）"
        $deployFlag = if ($Config -eq 'Debug') { '--debug' } else { '--release' }
        & $windeployqt $deployFlag --no-translations --sql $exe
    } else {
        Write-Hint "未找到 windeployqt，跳过运行库部署。"
    }
}

# ===================== 运行 =====================
if ($Run) {
    if (-not (Test-Path $exe)) { Fail "未找到可执行文件：$exe" }
    Write-Step "运行（工作目录：$srcDir）"
    Push-Location $srcDir
    try { & $exe } finally { Pop-Location }
}
