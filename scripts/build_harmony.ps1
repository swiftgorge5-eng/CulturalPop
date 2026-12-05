param(
    [ValidateSet('debug', 'release')]
    [string]$Kind = 'debug'
)

$ErrorActionPreference = 'Stop'
if (-not (Get-Command hvigorw -ErrorAction SilentlyContinue)) {
    throw '请先安装官方 HarmonyOS 命令行工具并将 bin 加入 PATH。'
}
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    if ($Kind -eq 'debug') {
        & hvigorw assembleHap --mode module -p 'module=entry@default' -p 'product=default' -p 'buildMode=debug' --no-daemon
    } else {
        & hvigorw assembleApp --mode project -p 'product=default' -p 'buildMode=release' --no-daemon
    }
    if ($LASTEXITCODE -ne 0) { throw "Hvigor 失败，退出码 $LASTEXITCODE" }
} finally {
    Pop-Location
}
