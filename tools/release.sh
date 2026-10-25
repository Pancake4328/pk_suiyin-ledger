#!/usr/bin/env bash
# 三十四期 F5：三渠道发布脚本（入仓版，替代已退役的 ~/release_channel.sh）
#
# 用法：
#   tools/release.sh <alpha|beta|prod> <版本号> <发布说明.md> [--dry-run]
#
# 做的事（严格按序）：
#   ① 前置检查（分支/工作区/版本号/说明文件）
#   ② 切换渠道生效文件（调用仓库内 ./release_channel.sh）
#   ③ 构建 APK（三 flavor 之一）+ Web zip
#   ④ git tag + push（同名 tag 已存在则先删本地/远端）
#   ⑤ Gitea API 建 Release（已存在则先删）+ 上传 APK/Web 附件
#   ⑥ 逐个附件回读字节数，与本地文件比对
#   ⑦ 恢复工作区（渠道生效文件与 pubspec.lock）
#
# 凭据：从 `git remote get-url origin` 解析（与仓库现状一致，不在此脚本落盘）。
# 发布说明正文**禁止**使用反引号（会被 shell 当命令替换）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CH="${1:-}"; VER="${2:-}"; NOTES="${3:-}"; MODE="${4:-}"; REUSE="${REUSE_BUILD:-0}"
case "$CH" in alpha|beta|prod) ;; *)
  echo "用法: tools/release.sh <alpha|beta|prod> <版本号> <发布说明.md> [--dry-run]" >&2
  exit 2 ;;
esac
[[ "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "版本号格式应为 X.Y.Z（收到：$VER）" >&2; exit 2; }
[ -f "$NOTES" ] || { echo "找不到发布说明文件：$NOTES" >&2; exit 2; }
case "$MODE" in --dry-run|--reuse-build) ;; "") ;; *) echo "未知参数：$MODE" >&2; exit 2 ;; esac
[ "$MODE" = "--reuse-build" ] && REUSE=1

case "$CH" in alpha|beta) SUF="-$CH" ;; prod) SUF="" ;; esac
TAG="v$VER$SUF"
CHANNEL_NAME=$([ "$CH" = prod ] && echo "正式版" || ([ "$CH" = beta ] && echo "公测版" || echo "内测版"))

run() {
  if [ "$MODE" = "--dry-run" ]; then printf '  [dry-run] %s\n' "$*"; else "$@"; fi
}

restore_tree() {
  git checkout -- app/lib/src/data/changelog.dart app/lib/src/shared/channel_config.dart 2>/dev/null || true
  git checkout -- app/pubspec.lock 2>/dev/null || true
}
trap restore_tree EXIT

echo "== 发布：渠道=$CH 版本=$VER tag=$TAG $([ "$MODE" = "--dry-run" ] && echo '（dry-run，不做实际改动）') =="

# ① 前置检查
CUR_BRANCH="$(git branch --show-current)"
if [ "$CUR_BRANCH" != "main" ]; then
  if [ "$MODE" = "--dry-run" ]; then
    echo "  ! 当前分支 $CUR_BRANCH（真发必须在 main；dry-run 放行）"
  else
    echo "✗ 必须在 main 分支发布（当前：$CUR_BRANCH）" >&2; exit 3
  fi
fi
PUB_VER="$(grep -m1 '^version:' app/pubspec.yaml | sed -E 's/version: ([0-9.]+).*/\1/')"
[ "$PUB_VER" = "$VER" ] || { echo "✗ pubspec 版本($PUB_VER) 与参数($VER) 不一致" >&2; exit 3; }
echo "  ✓ 分支检查通过（$CUR_BRANCH）/ pubspec $PUB_VER"

# ② 渠道生效文件
echo "-- 渠道切换"
run bash ./release_channel.sh "$CH"

# ③ 构建
export PATH="/home/pancake/flutter/bin:$PATH" JAVA_HOME=/home/pancake/jdk17
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_SKIP_UPDATE_CHECK=true
APK="app/build/app/outputs/flutter-apk/app-$CH-release.apk"
WEB_ZIP="$ROOT/app/build/suiyin-ledger-web-$TAG.zip"

if [ "$MODE" = "--dry-run" ]; then
  echo "  [dry-run] cd app && flutter build apk --release --flavor $CH --dart-define=APP_CHANNEL=$CH"
  echo "  [dry-run] cd app && flutter build web --release --dart-define=APP_CHANNEL=$CH && zip -qr $WEB_ZIP build/web"
elif [ "$REUSE" = "1" ] && [ -f "$APK" ] && [ -f "$WEB_ZIP" ]; then
  echo "-- 复用已有构建产物（--reuse-build）"
  echo "  ✓ APK $(stat -c%s "$APK") bytes / Web zip $(stat -c%s "$WEB_ZIP") bytes"
else
  echo "-- 构建 APK"
  (cd app && flutter build apk --release --flavor "$CH" --dart-define=APP_CHANNEL="$CH" 2>&1 | tail -3)
  [ -f "$APK" ] || { echo "✗ APK 构建失败：$APK" >&2; exit 4; }
  echo "  ✓ APK $(stat -c%s "$APK") bytes"
  echo "-- 构建 Web"
  (cd app && flutter build web --release --dart-define=APP_CHANNEL="$CH" 2>&1 | tail -1)
  (cd app/build/web && zip -qr "$WEB_ZIP" .)
  echo "  ✓ Web zip $(stat -c%s "$WEB_ZIP") bytes"
fi

# ④ tag
REMOTE_URL="$(git remote get-url origin)"
API_USER="$(printf '%s' "$REMOTE_URL" | sed -E 's#.*://([^:]+):[^@]+@.*#\1#')"
API_PASS="$(printf '%s' "$REMOTE_URL" | sed -E 's#.*://[^:]+:([^@]+)@.*#\1#')"
if [ -z "$API_PASS" ] || [ "$API_USER" = "$REMOTE_URL" ]; then
  echo "✗ 无法从 remote URL 解析凭据（需 http://<用户>:<口令或token>@host/...）" >&2; exit 5
fi
# 账号口令用 Basic Auth；若给的是 API token（40 位十六进制）也可当口令用，Gitea 同样接受。
AUTH=(-u "$API_USER:$API_PASS")
HOST="$(printf '%s' "$REMOTE_URL" | sed -E 's#.*://[^@]+@([^/]+)/.*#\1#')"
SLUG="$(printf '%s' "$REMOTE_URL" | sed -E 's#\.git$##' | sed -E 's#.*/([^/]+/[^/]+)$#\1#')"
BASE="http://$HOST/api/v1/repos/$SLUG"
echo "-- tag $TAG"
if [ "$MODE" = "--dry-run" ]; then
  echo "  [dry-run] git tag -f $TAG && git push -f origin $TAG"
else
  EXISTING_COMMIT="$(git rev-parse -q --verify "$TAG^{commit}" 2>/dev/null || true)"
  HEAD_COMMIT="$(git rev-parse HEAD)"
  if [ "$EXISTING_COMMIT" = "$HEAD_COMMIT" ]; then
    echo "  ✓ tag 已指向当前提交，跳过重打（避免标签对象变动牵连 Release）"
  else
    git tag -f "$TAG" -m "碎银本 $TAG（$CHANNEL_NAME）" >/dev/null
    git push -f origin "$TAG" 2>&1 | tail -1
  fi
fi

# ⑤ 建 Release（同名先删）
echo "-- Release"
if [ "$MODE" = "--dry-run" ]; then
  echo "  [dry-run] 删除同名 Release（若有）→ POST $BASE/releases → 上传 2 个附件"
else
  OLD_JSON="$(curl -s "${AUTH[@]}" "$BASE/releases/tags/$TAG")"
  OLD_ID="$(printf '%s' "$OLD_JSON" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("id",""))' 2>/dev/null || true)"
  if [ -n "$OLD_ID" ]; then
    APK_SZ="$(stat -c%s "$APK")"; WEB_SZ="$(stat -c%s "$WEB_ZIP")"
    SAME="$(printf '%s' "$OLD_JSON" | APK_SZ="$APK_SZ" WEB_SZ="$WEB_SZ" python3 -c '
import json, os, sys
d = json.load(sys.stdin)
apk, web = int(os.environ["APK_SZ"]), int(os.environ["WEB_SZ"])
tag = d["tag_name"]
assets = {a["name"]: a["size"] for a in d.get("assets", [])}
ok = (assets.get("suiyin-ledger-" + tag + ".apk") == apk
      and assets.get("suiyin-ledger-web-" + tag + ".zip") == web
      and len(d.get("assets", [])) == 2)
print("1" if ok else "0")
')"
    if [ "$SAME" = "1" ]; then
      echo "  ✓ Release 已存在且两个附件字节数一致(id=$OLD_ID)，跳过重建与重传"
      echo "== 完成：$TAG（$CHANNEL_NAME） =="
      exit 0
    fi
    echo "  同名 Release 需重建(id=$OLD_ID)，先删除"
    curl -s -o /dev/null -X DELETE "${AUTH[@]}" "$BASE/releases/$OLD_ID"
  fi
  python3 - "$TAG" "$NOTES" "$CHANNEL_NAME" <<'PY'
import json, sys
tag, notes, name = sys.argv[1], sys.argv[2], sys.argv[3]
body = open(notes, encoding='utf-8').read()
payload = {
    "tag_name": tag,
    "name": f"{tag} · 碎银本{name}",
    "body": body,
    "prerelease": tag.endswith(('-alpha', '-beta')),
    "draft": False,
}
open('app/build/p34_payload.json', 'w', encoding='utf-8').write(json.dumps(payload, ensure_ascii=False))
PY
  RID=""
  for i in 1 2 3; do
    RID="$(curl -s -X POST "$BASE/releases" "${AUTH[@]}" \
      -H 'Content-Type: application/json' --data-binary @app/build/p34_payload.json \
      | python3 -c 'import sys,json;print(json.load(sys.stdin).get("id",""))' 2>/dev/null || true)"
    [ -n "$RID" ] && break
    echo "  第 $i 次建 Release 失败，5 秒后重试"; sleep 5
  done
  [ -n "$RID" ] || { echo "✗ Release 创建失败（tag 已推送，需手工补建）" >&2; exit 6; }
  echo "  ✓ Release id=$RID"
  curl -s -X POST "$BASE/releases/$RID/assets?name=suiyin-ledger-$TAG.apk" \
    "${AUTH[@]}" -F "attachment=@$APK" -o /dev/null -w '  apk 上传 HTTP %{http_code}\n'
  curl -s -X POST "$BASE/releases/$RID/assets?name=suiyin-ledger-web-$TAG.zip" \
    "${AUTH[@]}" -F "attachment=@$WEB_ZIP" -o /dev/null -w '  web 上传 HTTP %{http_code}\n'

  # ⑥ 附件字节数回读比对
  echo "-- 校验附件字节数"
  LOCAL_APK="$(stat -c%s "$APK")"; LOCAL_WEB="$(stat -c%s "$WEB_ZIP")"
  ACTUAL="$(curl -s "${AUTH[@]}" "$BASE/releases/$RID/assets")"
  python3 - "$ACTUAL" "$LOCAL_APK" "$LOCAL_WEB" <<'PY'
import json, sys
assets = {a['name']: a['size'] for a in json.loads(sys.argv[1])}
local_apk, local_web = int(sys.argv[2]), int(sys.argv[3])
apk = next((s for n, s in assets.items() if n.endswith('.apk')), None)
web = next((s for n, s in assets.items() if n.endswith('.zip')), None)
problems = []
if apk != local_apk: problems.append(f"APK 远端 {apk} != 本地 {local_apk}")
if web != local_web: problems.append(f"Web 远端 {web} != 本地 {local_web}")
if problems:
    print("✗ 附件校验失败：" + "；".join(problems)); sys.exit(1)
print(f"  ✓ APK {apk} bytes / Web {web} bytes 与本地一致")
PY
fi

echo "== 完成：$TAG（$CHANNEL_NAME）$([ "$MODE" = "--dry-run" ] && echo '［dry-run］') =="
