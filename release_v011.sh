#!/bin/bash
# v0.1.1 独立 Release：打 tag→建 release→传资产→清理 v0.1.0 误放资产
set -e
cd /home/pancake/bookkeeping
TOKEN=$(git remote get-url origin | sed -E 's#http://[^:]+:([^@]+)@.*#\1#')
BASE="http://192.168.5.175:8418/api/v1/repos/hermes/bookkeeping"

echo "===== ① 打 tag v0.1.1-alpha 并推送 ====="
git tag v0.1.1-alpha
git push origin v0.1.1-alpha 2>&1 | tail -1

echo "===== ② 创建新 Release ====="
BODY=$(cat <<'EOF'
# 记账软件 v0.1.1-alpha（修复版）

## 🔧 修复内容
- **Android 运行时崩溃修复**：`dlopen libsqlite3.so not found`（M1.2 系统库方案污染 Android）→ 恢复官方预编译方案 + ghfast.top 国内代理下载，sqlite3.so 已打进 APK
- Gradle 国内镜像：腾讯发行版 + 阿里云 maven 仓库（构建不再依赖外部源）

## ✅ 验证
- flutter test 44 项全过
- flutter analyze 零 issue（含 warning）
- APK 56.1MB（含 android 原生 sqlite3.so），Web 构建成功

## 📦 产物
- `bookkeeping-v0.1.1-alpha.apk`（Android 安装包，修复版）
- `bookkeeping-v0.1.1-alpha-web.tar.gz`（Web 站点包，修复版）
EOF
)
RL=$(curl -s -X POST "${BASE}/releases" \
  -H "Authorization: token ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d "$(jq -n --arg tag "v0.1.1-alpha" --arg name "v0.1.1-alpha（修复版）" --arg body "$BODY" \
        '{tag_name:$tag, name:$name, body:$body, prerelease:true}')")
RID=$(echo "$RL" | jq -r '.id')
echo "新 Release id: $RID"

echo "===== ③ 上传产物到新 Release ====="
curl -s -X POST "${BASE}/releases/${RID}/assets?name=bookkeeping-v0.1.1-alpha.apk" \
  -H "Authorization: token ${TOKEN}" \
  -F "attachment=@app/build/app/outputs/flutter-apk/app-release.apk" | jq -r '.name + " ✓"'
curl -s -X POST "${BASE}/releases/${RID}/assets?name=bookkeeping-v0.1.1-alpha-web.tar.gz" \
  -H "Authorization: token ${TOKEN}" \
  -F "attachment=@/tmp/bookkeeping-web-v011.tar.gz" | jq -r '.name + " ✓"'

echo "===== ④ 清理 v0.1.0 release(id=3) 的误放资产 ====="
for AID in $(curl -s "${BASE}/releases/3" -H "Authorization: token ${TOKEN}" | jq -r '.assets[] | select(.name | contains("v0.1.1")) | .id'); do
  curl -s -X DELETE "${BASE}/releases/3/assets/${AID}" -H "Authorization: token ${TOKEN}" -w "删除资产 $AID: %{http_code}\n" -o /dev/null
done
# 还原 v0.1.0 body（去掉 v0.1.1 补丁段）
OLD=$(curl -s "${BASE}/releases/3" -H "Authorization: token ${TOKEN}" | jq -r '.body')
CLEAN=$(echo "$OLD" | sed '/^## 🔧 v0.1.1 补丁/,/v0.1.1-alpha-web.tar.gz/d' | sed '/^---$/N;/---\n\n$/d')
curl -s -X PATCH "${BASE}/releases/3" -H "Authorization: token ${TOKEN}" -H "Content-Type: application/json" \
  -d "$(jq -n --arg body "$CLEAN" '{body:$body}')" | jq -r '"v0.1.0 body 已还原"'

echo "===== ⑤ 双 Release 资产清单 ====="
echo "--- v0.1.0 (id 3) ---"
curl -s "${BASE}/releases/3" -H "Authorization: token ${TOKEN}" | jq -r '.assets[] | "  " + .name'
echo "--- v0.1.1 (id ${RID}) ---"
curl -s "${BASE}/releases/${RID}" -H "Authorization: token ${TOKEN}" | jq -r '.assets[] | "  " + .name'