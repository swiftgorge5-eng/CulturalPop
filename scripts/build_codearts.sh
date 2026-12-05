#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
[ -f build-profile.json5 ] && [ -f entry/src/main/module.json5 ] || {
  printf '%s\n' '找不到鸿蒙工程。请在仓库根目录放置 build-profile.json5 和 entry。' >&2
  exit 2
}

case "${1:-debug}" in
  debug)
    artifact_root=entry/build
    extension=hap
    set -- assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug
    ;;
  release)
    artifact_root=build
    extension=app
    set -- assembleApp --mode project -p product=default -p buildMode=release
    ;;
  *) printf '%s\n' '用法：sh scripts/build_codearts.sh debug|release' >&2; exit 2 ;;
esac

if [ -n "${HVIGOR_BIN:-}" ]; then
  tool=$HVIGOR_BIN
  case "$tool" in
    /*) [ -x "$tool" ] || { printf '%s\n' 'HVIGOR_BIN 不是可执行文件。' >&2; exit 127; } ;;
    *) printf '%s\n' 'HVIGOR_BIN 必须是官方工具的绝对路径。' >&2; exit 2 ;;
  esac
elif command -v hvigorw >/dev/null 2>&1; then
  tool=hvigorw
elif [ -f ./hvigorw ]; then
  # Git/Windows 解压可能丢失可执行位；官方 Linux wrapper 是 shell 脚本。
  tool=./hvigorw
elif command -v hvigor >/dev/null 2>&1; then
  tool=hvigor
else
  printf '%s\n' '找不到 Hvigor。请在 CodeArts Build 添加 HarmonyOS 构建步骤，选择 HarmonyOS-5.0.0-API12；若工具未加入 PATH，请将官方可执行文件的绝对路径设为 HVIGOR_BIN。' >&2
  exit 127
fi

printf 'Running %s (%s)\n' "$tool" "$1"
if [ "$tool" = ./hvigorw ] && [ ! -x "$tool" ]; then
  sh "$tool" "$@" --no-daemon
else
  "$tool" "$@" --no-daemon
fi

artifacts=''
if [ -d "$artifact_root" ]; then
  artifacts=$(find "$artifact_root" -type f -path "*/outputs/*" -name "*.$extension" -print | sort)
fi
if [ -z "$artifacts" ]; then
  printf 'Hvigor 已退出，但未在 %s 的 outputs 中找到 .%s；请核对构建任务和输出路径。\n' "$artifact_root" "$extension" >&2
  exit 3
fi
case "$extension" in hap) label=HAP ;; app) label=APP ;; esac
printf '%s\n' "$artifacts" | while IFS= read -r artifact; do
  printf '%s: %s\n' "$label" "$artifact"
done
