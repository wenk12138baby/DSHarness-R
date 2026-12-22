#!/bin/bash
# ============================================================================
#  build-apk.sh —— DeepSeek Harness R 出包脚本
# ----------------------------------------------------------------------------
#  用法：
#     bash tool/build-apk.sh                 # 出 release APK 并归档到 20-产物/
#     bash tool/build-apk.sh --no-archive    # 只编译，不归档
#
#  这个脚本把 fnOS / 本机工具链上的四个坑全部固化（详见 05-工具链/版本记录.md）：
#    1. Java 默认 posix_spawn 被 fnOS trimacl 拒绝 → env.sh 已 export JAVA_TOOL_OPTIONS=VFORK
#    2. 工作区路径含中文：Flutter 工具链按 ISO-8859-1 读 local.properties，
#       所以 flutter 命令跑完后必须把该文件转成 \uXXXX 转义再调 gradlew
#    3. AGP 9.3 lint 需要 JDK 21 → 已在 gradle 里关闭 release lint 门禁
#    4. arm64-only 必须用 gradle.properties 的 target-platform 属性声明
#
#  为什么不用 `flutter build apk`：它会用 UTF-8 重写 local.properties 再调 gradle，
#  在中文路径下必然失败。本脚本拆成 `flutter pub get` + `gradlew assembleRelease` 两步。
#  唯一例外是 `flutter build apk --config-only`（只写配置、不编译），它只用来把
#  pubspec.yaml 的 version: 刷进 local.properties，必须跑在转义步骤之前。
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
WORKSPACE="$(cd "$PROJECT_DIR/../.." && pwd)"

# ── 环境 ─────────────────────────────────────────────────────────────────────
# shellcheck disable=SC1091
source "$WORKSPACE/05-工具链/脚本/env.sh" >/dev/null 2>&1
export PUB_HOSTED_URL="${PUB_HOSTED_URL:-https://pub.flutter-io.cn}"
export FLUTTER_STORAGE_BASE_URL="${FLUTTER_STORAGE_BASE_URL:-https://storage.flutter-io.cn}"

ARCHIVE=1
[[ "${1:-}" == "--no-archive" ]] && ARCHIVE=0

cd "$PROJECT_DIR"

log() { printf '\n\033[1;34m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf '\n\033[1;31m[失败]\033[0m %s\n' "$*" >&2; exit 1; }

# 把 local.properties 里的非 ASCII 字符（中文路径）转成 \uXXXX 转义。
# Flutter 工具链 FlutterAppPluginLoaderPlugin 用 Properties.load(InputStream)（ISO-8859-1）
# 读这个文件，UTF-8 中文路径会变乱码导致 includeBuild 找不到 Flutter SDK。
# 幂等：已转义的内容再跑一遍结果不变，所以可以安全地在多处调用。
escape_local_properties() {
  local p="$PROJECT_DIR/android/local.properties"
  [[ -f "$p" ]] || die "缺 $p"
  python3 - "$p" <<'PY'
import re, sys
p = sys.argv[1]
src = open(p, encoding='utf-8').read()
esc = lambda m: f"{m.group(1)}=" + ''.join(c if ord(c) < 128 else '\\u%04x' % ord(c) for c in m.group(2))
open(p, 'w', encoding='ascii').write(re.sub(r'^([^#\n]+?)=(.*)$', esc, src, flags=re.M))
PY
}

# ── 0. 前置检查 ──────────────────────────────────────────────────────────────
log "前置检查"
command -v flutter >/dev/null || die "flutter 不在 PATH，先 source env.sh"
command -v java    >/dev/null || die "java 不在 PATH"
[[ -d packages/dsh_client ]] || die "缺 packages/dsh_client"
grep -q '^target-platform=android-arm64$' android/gradle.properties \
  || die "android/gradle.properties 必须含 target-platform=android-arm64"

# 版本号一致性自检（仅警告）：`flutter pub get` 不会更新 local.properties 里的
# flutter.versionName / flutter.versionCode，改了 pubspec.yaml 的 version: 后会按
# 旧版本号出包、直到最后 aapt 校验才失败。下面第 1.5 步的 --config-only 会修正它。
PUB_VERSION="$(grep -E '^version:' pubspec.yaml | awk '{print $2}')"
PUB_VERSION_NAME="${PUB_VERSION%%+*}"
LP_VERSION_NAME="$(grep -E '^flutter\.versionName=' android/local.properties 2>/dev/null | cut -d= -f2- || true)"
if [[ -n "$LP_VERSION_NAME" && "$LP_VERSION_NAME" != "$PUB_VERSION_NAME" ]]; then
  printf '\n\033[1;33m[警告]\033[0m pubspec.yaml 是 %s，但 android/local.properties 的 flutter.versionName 是 %s（--config-only 会修正，无需手动改）\n' \
    "$PUB_VERSION_NAME" "$LP_VERSION_NAME"
fi

# 兜底转义：上次运行若在中途失败（例如 --config-only 已把 local.properties 写回
# UTF-8，随后 analyze/编译报错退出），文件会留在 UTF-8 态，下次直接跑 gradlew 的人
# 就会踩乱码坑。进入脚本先归位一次，让每次运行都从转义态起步；真正的成包前保障
# 仍是第 3 步（第 1/1.5/2 步的 flutter 命令会再次把它重写成 UTF-8）。
log "兜底转义 local.properties（中文路径 → \\uXXXX）"
escape_local_properties

# ── 1. 依赖与代码生成 ────────────────────────────────────────────────────────
log "flutter pub get"
flutter pub get 2>&1 | grep -vE '^\s*$|╔|║|╚|new version|upgrade|storage\.flutter|Picked up' || true

# ── 1.5 用 --config-only 刷新 local.properties 的版本号 ──────────────────────
# 坑：改 pubspec.yaml 的 version: 后，`flutter pub get` 不会重写 local.properties
# 里的 flutter.versionName / flutter.versionCode，第一次构建仍是旧版本号，
# 一路到最后的 aapt 校验才报错。`flutter build apk --config-only` 只生成配置、
# 不编译也不碰中文路径，正好用来把版本号刷进去。
# 注意：它会用 UTF-8 重写 local.properties，所以必须在下面的转义步骤【之前】跑。
log "flutter build apk --config-only（刷新 local.properties 版本号）"
flutter build apk --config-only --target-platform android-arm64 \
  2>&1 | grep -vE '^\s*$|╔|║|╚|new version|upgrade|storage\.flutter|Picked up' || true

# ── 2. 静态检查（error 即停）──────────────────────────────────────────────────
log "flutter analyze"
ANALYZE_OUT="$(flutter analyze 2>&1 || true)"
echo "$ANALYZE_OUT" | grep -E "^\s*(error|warning) •" && die "analyze 有 error/warning，先修"
echo "$ANALYZE_OUT" | grep -E "No issues found|issues? found" || true

# ── 3. 把 local.properties 转成 \uXXXX 转义 ─────────────────────────────────
log "转义 local.properties（中文路径 → \\uXXXX）"
escape_local_properties

# ── 4. 编译 ──────────────────────────────────────────────────────────────────
VERSION="$(grep -E '^version:' pubspec.yaml | awk '{print $2}')"
VERSION_NAME="${VERSION%%+*}"
log "gradlew assembleRelease  (version $VERSION)"
# 复核转义态：任何 flutter 命令（pub get / analyze / build --config-only）都会用
# UTF-8 重写 local.properties。如果脚本运行期间有人并发跑了别的 flutter 命令，
# 第 3 步的转义会被覆盖，gradlew 随后会以乱码路径失败，报错长这样：
#   Could not script .../è¥é±¼...  —— 极难定位。这里提前拦住并说清原因。
grep -q 'u80a5' android/local.properties \
  || die "local.properties 不是 \\u 转义态（可能被并发 flutter 命令重写），请勿在脚本运行期间跑其他 flutter 命令"
( cd android && ./gradlew assembleRelease \
    2>&1 | grep -vE '^\s*$|^> Task|WARNING|deprecated|Picked up|^w: |^See https|^- To |^This annotation|^\[Incubating|^Solution:|^> Configure|libraryVariants|suppressAgpWarnings' )

APK="$PROJECT_DIR/build/app/outputs/flutter-apk/app-release.apk"
[[ -f "$APK" ]] || die "没找到 APK：$APK"

# ── 5. 校验 APK 元数据 ───────────────────────────────────────────────────────
log "校验 APK"
AAPT="$(ls -d "$ANDROID_HOME"/build-tools/*/aapt 2>/dev/null | sort -V | tail -1)"
[[ -x "$AAPT" ]] || die "找不到 aapt"
BADGING="$("$AAPT" dump badging "$APK" 2>/dev/null)"
echo "$BADGING" | grep -q "name='com.wenkbaby.dshr2'"       || die "applicationId 不是 com.wenkbaby.dshr2"
echo "$BADGING" | grep -q "versionName='$VERSION_NAME'"      || die "versionName 不是 $VERSION_NAME"
echo "$BADGING" | grep -q "sdkVersion:'26'"                 || die "minSdk 不是 26"
echo "$BADGING" | grep -q "native-code: 'arm64-v8a'$"       || die "ABI 不是仅 arm64-v8a：$(echo "$BADGING" | grep native-code)"
echo "$BADGING" | grep -q "application-label:'DS Harness R'"       || die "应用名不对"
echo "$BADGING" | grep -E "^package|native-code|application-label:" | sed 's/^/    /'
SIZE="$(du -h "$APK" | cut -f1)"
echo "    大小: $SIZE"

# ── 6. 归档 ──────────────────────────────────────────────────────────────────
if [[ "$ARCHIVE" == "1" ]]; then
  OUT_DIR="$WORKSPACE/20-产物/deepseek-harness-r"
  mkdir -p "$OUT_DIR"
  OUT="$OUT_DIR/dsh-r-v${VERSION_NAME}-arm64.apk"
  cp "$APK" "$OUT"
  ( cd "$OUT_DIR" && sha256sum "dsh-r-v${VERSION_NAME}-arm64.apk" > "dsh-r-v${VERSION_NAME}-arm64.apk.sha256" )
  chmod -R u+rwX "$OUT_DIR"
  # 规范：同项目只留最近 3 版
  ( cd "$OUT_DIR" && ls -t dsh-r-v*-arm64.apk 2>/dev/null | tail -n +4 | xargs -r rm -f )
  ( cd "$OUT_DIR" && ls -t dsh-r-v*-arm64.apk.sha256 2>/dev/null | tail -n +4 | xargs -r rm -f )
  log "已归档：$OUT"
  ( cd "$OUT_DIR" && cat "dsh-r-v${VERSION_NAME}-arm64.apk.sha256" )
fi

log "完成 ✅"
