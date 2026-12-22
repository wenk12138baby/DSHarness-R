#!/bin/bash
# ============================================================================
#  adb-log.sh —— DSH R 真机诊断日志 / 设备信息一键脚本（只读）
# ----------------------------------------------------------------------------
#  用法：
#     bash tool/adb-log.sh <子命令> [grep 过滤]
#     bash tool/adb-log.sh log                      # 实时看 `adb logcat -s flutter`（Ctrl-C 退出）
#     bash tool/adb-log.sh log "DSHR/(bridge|shell)" # 同样实时，但只留匹配 grep -E 的行
#     bash tool/adb-log.sh dump                     # 导出最近一批 flutter 日志（不阻塞）
#     bash tool/adb-log.sh dump "elapsed="          # 导出并过滤（无匹配时输出空，不报错）
#     bash tool/adb-log.sh clear                    # 清空 logcat 缓冲（会中断别人的实时查看）
#     bash tool/adb-log.sh dev                      # 设备型号 / Android 版本 / 系统 WebView 版本
#     bash tool/adb-log.sh app                      # 已安装的 DSH R 包版本
#     bash tool/adb-log.sh disconnect               # 断开无线 adb，把手机让给电脑
#
#  环境变量：
#     ADB_SERIAL   目标设备（host:port；不设则尝试 mDNS 自动发现）
#     ADB          adb 可执行文件（默认 PATH 里的 adb）
#     PACKAGE      覆盖包名（默认 com.wenkbaby.dshr2）
#
#  DSH R 的桥接层日志统一带 `DSHR/` 前缀（见 lib/shell/diag.dart），因为
#  `dart:developer` 的 log() 在 release 下也会落到 logcat 的 `flutter` tag。
#  过滤某个模块（脚本内建过滤，推荐）：
#     bash tool/adb-log.sh log "DSHR/(bridge|shell)"
#  也可以自己接管道（等价）：
#     bash tool/adb-log.sh log | grep -E 'DSHR/bridge'
#
#  ── 电脑端查看（同一台手机只能被一台机器连接）─────────────────────────────
#
#  手机的无线 adb 一次只服务一个客户端。要在电脑上看日志，必须**先让 本机侧
#  放手**，再由电脑连上去：
#
#   1) 本机侧先释放手机：
#        bash tool/adb-log.sh disconnect
#   2) 电脑侧（已装 Android platform-tools，`adb` 在 PATH 里）连接：
#        adb connect <手机IP:端口>
#        adb logcat -s flutter
#   3) 想在电脑上只看桥接层：
#        adb logcat -s flutter | grep -E 'DSHR/(bridge|shell)'
#   4) 看完要还给 本机侧：电脑上 `adb disconnect <手机IP:端口>`，
#      之后在 本机任何子命令（如 `bash tool/adb-log.sh app`）会自动重连。
#
#  硬约束：本脚本**只读**。除 `clear`（清缓冲）与 `disconnect`（释放连接）外
#  不写设备，绝不执行 install / uninstall / am start / am force-stop / input。
# ============================================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ── 默认值 ───────────────────────────────────────────────────────────────────
# adb 默认取 PATH 里的 adb，可用 ADB 覆盖；目标设备用 ADB_SERIAL=host:port
# 指定，或由 mDNS 自动发现（`adb mdns services` 里 `*_adb-tls-connect._tcp` 那条）。
ADB_BIN="${ADB:-adb}"
SERIAL="${ADB_SERIAL:-}"
PACKAGE="${PACKAGE:-com.wenkbaby.dshr2}"

# 手机每次重开无线调试端口都会变：没显式给 ADB_SERIAL 时尝试 mDNS 自动发现。
if [ -z "${ADB_SERIAL:-}" ]; then
  MDNS_SERIAL="$("$ADB_BIN" mdns services 2>/dev/null | awk '/_adb-tls-connect\._tcp/{print $3; exit}')"
  [ -n "$MDNS_SERIAL" ] && SERIAL="$MDNS_SERIAL"
fi
if [ -z "$SERIAL" ]; then
  echo "adb-log: 未指定设备，请设置 ADB_SERIAL=host:port（或先配对无线调试并通过 mDNS 发现）" >&2
  exit 1
fi

# logcat 的 flutter tag（dart:developer log() 的落点）。
LOGCAT_TAGS="flutter"

usage() {
  cat <<'EOF'
用法: bash tool/adb-log.sh <子命令> [grep 过滤]

子命令:
  log [过滤]   实时查看 `adb logcat -s flutter`（Ctrl-C 退出）
               给了过滤参数时只保留匹配 `grep -E` 的行
  dump [过滤]  导出最近的 flutter 日志后退出（不阻塞），同样支持过滤
  clear        清空 logcat 缓冲（会中断其他人的实时查看）
  dev          打印设备型号 / Android 版本 / 系统 WebView 版本
  app          打印 DSH R 已安装版本
  disconnect   断开无线 adb（把手机让给电脑用）

过滤示例:
  bash tool/adb-log.sh log "DSHR/(bridge|shell)"
  bash tool/adb-log.sh dump "elapsed="

电脑端查看（需先在本机跑 disconnect）:
  bash tool/adb-log.sh disconnect
  adb connect <手机IP:端口>
  adb logcat -s flutter

环境变量:
  ADB_SERIAL  目标设备（host:port；不设则 mDNS 自动发现）
  ADB         adb 可执行文件（默认 PATH 里的 adb）
  PACKAGE     包名（默认 com.wenkbaby.dshr2）
EOF
}

die() {
  echo "adb-log: $*" >&2
  exit 1
}

# ── 前置检查 ─────────────────────────────────────────────────────────────────
[[ -x "$ADB_BIN" ]] || die "adb 不可执行: $ADB_BIN（可用 ADB=/path/to/adb 覆盖）"
command -v timeout >/dev/null 2>&1 || true

# 先 connect：无线 adb 断开后 `adb -s ...` 会直接报 device not found。
# `adb connect` 对已连接的设备是幂等的，输出 "already connected to ..."。
connect_device() {
  # connect 自身没有 -s，目标就是 host:port。
  if [[ "$SERIAL" == *:* ]]; then
    "$ADB_BIN" connect "$SERIAL" >/dev/null 2>&1 || true
  fi
  local state
  state="$("$ADB_BIN" -s "$SERIAL" get-state 2>/dev/null || true)"
  if [[ "$state" != "device" ]]; then
    die "设备 $SERIAL 不可用（adb get-state = '${state:-<empty>}'）"
  fi
}

# ── 子命令 ───────────────────────────────────────────────────────────────────
#
# log / dump 的可选 $1 = grep -E 过滤表达式。空串等价于不过滤（行为与旧版一致）。
# 注意 grep 无匹配时退出码是 1，`set -u` 不管它，但这里仍显式兜住，避免管道把
# 「没有匹配」误报成脚本失败。

cmd_log() {
  local filter="${1:-}"
  connect_device
  if [[ -z "$filter" ]]; then
    echo "== 实时日志（tag=$LOGCAT_TAGS，Ctrl-C 退出）==" >&2
    # exec 让 Ctrl-C 直接信号 adb，不留下孤儿进程。
    exec "$ADB_BIN" -s "$SERIAL" logcat -s "$LOGCAT_TAGS"
  fi
  echo "== 实时日志（tag=$LOGCAT_TAGS，过滤: $filter，Ctrl-C 退出）==" >&2
  # 管道两边同属一个前台进程组，Ctrl-C 会同时打到 adb 与 grep；
  # exec 替换掉本 shell，退出时不留孤儿。
  exec bash -c '"$1" -s "$2" logcat -s "$3" | grep -E -- "$4"' _ \
    "$ADB_BIN" "$SERIAL" "$LOGCAT_TAGS" "$filter"
}

cmd_dump() {
  local filter="${1:-}"
  connect_device
  # -d = dump 后退出；不加 -d 会一直挂着。
  if [[ -z "$filter" ]]; then
    "$ADB_BIN" -s "$SERIAL" logcat -d -s "$LOGCAT_TAGS"
    return 0
  fi
  # 无匹配时 grep 返回 1 → 这里吞掉，输出空但不算失败。
  "$ADB_BIN" -s "$SERIAL" logcat -d -s "$LOGCAT_TAGS" | grep -E -- "$filter" || true
}

cmd_clear() {
  connect_device
  "$ADB_BIN" -s "$SERIAL" logcat -c
  echo "已清空 logcat 缓冲（$SERIAL）"
}

# 断开无线 adb：把手机让给别的机器（电脑）。不 connect、不需要设备在线。
cmd_disconnect() {
  echo "断开无线 adb: $SERIAL"
  local out
  out="$("$ADB_BIN" disconnect "$SERIAL" 2>&1 || true)"
  echo "adb 返回: ${out:-<empty>}"
  if [[ "$out" == *"disconnected"* ]]; then
    echo "已释放 $SERIAL（电脑可以 adb connect 了；本机侧下次跑子命令会自动重连）"
  else
    echo "未确认断开（可能本来就没连）。如需强制释放，可在电脑侧先跑一次 adb disconnect。"
  fi
}

# 读一个系统属性；取不到时回显 "unknown"，不报错。
prop() {
  local value
  value="$("$ADB_BIN" -s "$SERIAL" shell getprop "$1" 2>/dev/null | tr -d '\r' || true)"
  echo "${value:-unknown}"
}

cmd_dev() {
  connect_device
  local model brand release sdk abi webview
  model="$(prop ro.product.model)"
  brand="$(prop ro.product.brand)"
  release="$(prop ro.build.version.release)"
  sdk="$(prop ro.build.version.sdk)"
  abi="$(prop ro.product.cpu.abi)"
  # 系统 WebView 版本：优先 `dumpsys webviewupdate`（Android 7+ 权威来源）。
  webview="$("$ADB_BIN" -s "$SERIAL" shell dumpsys webviewupdate 2>/dev/null \
    | tr -d '\r' \
    | grep -m1 -E 'Current WebView package' \
    | sed -E 's/.*Current WebView package \(name, version\): *//' || true)"
  if [[ -z "$webview" ]]; then
    # 兜底：旧机器上读 webview 包的 versionName。
    webview="$("$ADB_BIN" -s "$SERIAL" shell dumpsys package com.google.android.webview 2>/dev/null \
      | tr -d '\r' | grep -m1 versionName | sed -E 's/.*versionName=//' || true)"
  fi
  echo "serial   : $SERIAL"
  echo "brand    : $brand"
  echo "model    : $model"
  echo "android  : $release (SDK $sdk)"
  echo "abi      : $abi"
  echo "webview  : ${webview:-unknown}"
}

cmd_app() {
  connect_device
  # `dumpsys package <pkg>` 里的 versionName（未安装时 grep 不到 → unknown）。
  local version
  version="$("$ADB_BIN" -s "$SERIAL" shell dumpsys package "$PACKAGE" 2>/dev/null \
    | tr -d '\r' | grep -m1 -E 'versionName=' | sed -E 's/.*versionName=//' || true)"
  echo "package  : $PACKAGE"
  echo "version  : ${version:-未安装/unknown}"
}

# ── 入口 ─────────────────────────────────────────────────────────────────────
main() {
  local sub="${1:-}"
  case "$sub" in
    log) cmd_log "${2:-}" ;;
    dump) cmd_dump "${2:-}" ;;
    clear) cmd_clear ;;
    dev) cmd_dev ;;
    app) cmd_app ;;
    disconnect) cmd_disconnect ;;
    '' | -h | --help | help) usage ;;
    *) usage >&2; die "未知子命令: $sub" ;;
  esac
}

main "$@"
