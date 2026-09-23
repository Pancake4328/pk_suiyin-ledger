#!/usr/bin/env bash
#
# release_channel.sh —— 渠道构建前切换「生效文件」（二十五期 F6，决策 D7）
#
# 思路（零运行时开销）：三个渠道各有一份**源文件**，App 只 import **生效文件**；
# 构建某渠道前，把该渠道源文件**原样复制**为生效文件（复制而非删改源文件）。
#
# 用法：
#   ./release_channel.sh <alpha|beta|prod>              # 只切换生效文件
#   ./release_channel.sh <alpha|beta|prod> --build      # 切换后执行 flutter build web
#   ./release_channel.sh <alpha|beta|prod> --build --release   # 其余参数透传给 flutter
#
# 切换的文件：
#   app/lib/src/data/changelog_<channel>.dart        -> app/lib/src/data/changelog.dart
#   app/lib/src/shared/channel_config_<channel>.dart -> app/lib/src/shared/channel_config.dart
#
# 防错：目标渠道源文件缺失或为空 → 明确报错并以非 0 退出（绝不静默用错文件）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHANGELOG_DIR="$ROOT/app/lib/src/data"
CONFIG_DIR="$ROOT/app/lib/src/shared"

usage() {
  echo "用法: $(basename "$0") <alpha|beta|prod> [--build] [flutter build 其余参数...]" >&2
}

CHANNEL="${1:-}"
case "$CHANNEL" in
  alpha | beta | prod) ;;
  *)
    usage
    echo "错误：渠道必须是 alpha / beta / prod（收到：'${CHANNEL:-<空>}'）" >&2
    exit 2
    ;;
esac
shift

# 复制并校验单个源文件。源缺失 / 为空 → 报错中止。
switch_file() {
  local src="$1" dst="$2" kind="$3"
  if [[ ! -f "$src" ]]; then
    echo "错误：缺少 $kind 源文件：$src（渠道 $CHANNEL）" >&2
    echo "      请先补齐该渠道文件，再执行发布。" >&2
    exit 1
  fi
  if [[ ! -s "$src" ]]; then
    echo "错误：$kind 源文件为空：$src（渠道 $CHANNEL）" >&2
    exit 1
  fi
  cp -- "$src" "$dst"
  echo "  ✓ $kind：$(basename "$src") -> $(basename "$dst")"
}

echo "== 渠道切换：$CHANNEL =="
switch_file "$CHANGELOG_DIR/changelog_${CHANNEL}.dart" \
  "$CHANGELOG_DIR/changelog.dart" "更新日志"
switch_file "$CONFIG_DIR/channel_config_${CHANNEL}.dart" \
  "$CONFIG_DIR/channel_config.dart" "渠道配置"

# 构建前校验：生效文件非空且确实包含该渠道标识（防止复制错文件 / 空文件）。
for dst in "$CHANGELOG_DIR/changelog.dart" "$CONFIG_DIR/channel_config.dart"; do
  if [[ ! -s "$dst" ]]; then
    echo "错误：切换后生效文件为空：$dst" >&2
    exit 1
  fi
done
if ! grep -q "channel: '$CHANNEL'" "$CHANGELOG_DIR/changelog.dart"; then
  echo "错误：生效更新日志未包含渠道 '$CHANNEL' 的记录（切换异常）" >&2
  exit 1
fi
if ! grep -q "channel: '$CHANNEL'" "$CONFIG_DIR/channel_config.dart"; then
  echo "错误：生效渠道配置未包含渠道 '$CHANNEL'（切换异常）" >&2
  exit 1
fi

# 可选：切换后立即构建（--build 之后的参数透传给 flutter build web）。
if [[ "${1:-}" == "--build" ]]; then
  shift
  cd "$ROOT/app"
  echo "== flutter build web --dart-define=APP_CHANNEL=$CHANNEL $* =="
  flutter build web --dart-define=APP_CHANNEL="$CHANNEL" "$@"
fi

echo "== 完成：$CHANNEL 生效文件已就绪（源文件未被修改）=="
