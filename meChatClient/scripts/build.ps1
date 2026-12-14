# Compatibility entry for the meChatClient editor tasks. See scripts/bootstrap.ps1.
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')][string]$Config = 'Release',
    [Alias('Setup')][switch]$ListEnv,
    [switch]$Clean,
    [switch]$Run,
    [string]$QtSdk,
    [string]$VcpkgRoot
)
$ErrorActionPreference = 'Stop'
$bootstrap = Join-Path $PSScriptRoot '../../scripts/bootstrap.ps1'
$clientDirectory = Split-Path -Parent $PSScriptRoot
& $bootstrap -Component Client -Config $Config -Build:(-not $ListEnv) -Run:$Run `
    -CleanFirst:$Clean -QtSdk $QtSdk -VcpkgRoot $VcpkgRoot `
    -WorkingDirectory $clientDirectory
