#!/usr/bin/env bash
# 三十四期 F5 建立；三十六期 F3 修正（按渠道改对应行，不再全局替换）
#
# 用法：tools/wiki_update.sh <版本带渠道，如 v1.6.0-alpha|v1.6.0> <期次描述> [alpha|beta|prod]
#   - channel 缺省 = 按版本后缀推断（-alpha → alpha，-beta → beta，无后缀 → prod）
# 行为：读 Home → 只改**该渠道那一行**的附件名 + 对应版本行 → PATCH → 回读校验
# 回归教训：早期版本用全局正则替换 APK 名，会把「正式版」行的附件名也改成 alpha 名。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

V="${1:-}"; DESC="${2:-}"; CH="${3:-}"
[ -n "$V" ] && [ -n "$DESC" ] || {
  echo "用法: tools/wiki_update.sh <版本，如 v1.6.0-alpha> <期次描述> [alpha|beta|prod]" >&2; exit 2; }
if [ -z "$CH" ]; then
  case "$V" in
    *-alpha) CH=alpha ;;
    *-beta) CH=beta ;;
    *) CH=prod ;;
  esac
fi
case "$CH" in alpha|beta|prod) ;; *)
  echo "渠道必须是 alpha / beta / prod（收到：$CH）" >&2; exit 2 ;;
esac

python3 - "$V" "$DESC" "$CH" <<'PYEOF'
import base64, json, re, subprocess, sys

ver, desc, channel = sys.argv[1], sys.argv[2], sys.argv[3]

def sh(cmd):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True).stdout

url = sh('git remote get-url origin').strip()
user = re.sub(r'.*://([^:]+):[^@]+@.*', r'\1', url)
password = re.sub(r'.*://[^:]+:([^@]+)@.*', r'\1', url)
host = re.sub(r'.*://[^@]+@([^/]+)/.*', r'\1', url)
slug = re.sub(r'\.git$', '', url)
slug = re.sub(r'.*/([^/]+/[^/]+)$', r'\1', slug)
base = f'http://{host}/api/v1/repos/{slug}'
auth = f'-u "{user}:{password}"'
apk = f'suiyin-ledger-{ver}.apk'

LABELS = {'prod': '正式版', 'beta': '公测版', 'alpha': '内测版'}

def get_home():
    raw = sh(f'curl -s {auth} "{base}/wiki/page/Home"')
    return base64.b64decode(json.loads(raw)['content_base64']).decode('utf-8')

def set_row_apk(text, label):
    pat = re.compile(r'(\|\s*\**' + re.escape(label) + r'\**\s*\|[^|\n]*\|)\s*`[^`]*\.apk`')
    return pat.sub(lambda m: m.group(1) + f' `{apk}`', text, count=1)

def row_apk(text, label):
    m = re.search(r'\|\s*\**' + re.escape(label) + r'\**\s*\|[^|\n]*\|\s*`([^`]*\.apk)`', text)
    return m.group(1) if m else None

old = get_home()
new = old

if channel == 'prod':
    new = set_row_apk(new, '正式版')
    new = re.sub(r'\*\*当前版本：v\d+\.\d+\.\d+（正式版）\*\*',
                 f'**当前版本：{ver}（正式版）**', new)
elif channel == 'beta':
    new = set_row_apk(new, '公测版')
    new = re.sub(r'公测版最新 `v\d+\.\d+\.\d+(?:-beta)?`', f'公测版最新 `{ver}`', new)
else:
    new = set_row_apk(new, '内测版')
    new = re.sub(r'内测版最新 `v\d+\.\d+\.\d+(?:-alpha)?`', f'内测版最新 `{ver}`', new)
    new = re.sub(r'（(?:二十[七八九]|三十|三十[一二三四五六七八九]|四十)期：[^）]*）', f'（{desc}）', new)

if new == old:
    print(f'  Wiki 无变化（{channel} 行已是 {ver}）')
    sys.exit(0)

payload = {'title': 'Home',
           'content_base64': base64.b64encode(new.encode()).decode(),
           'message': f'wiki: {channel} 更新至 {ver}'}
open('app/build/wiki_payload.json', 'w', encoding='utf-8').write(
    json.dumps(payload, ensure_ascii=False))
code = sh(f'curl -s -o /dev/null -w "%{{http_code}}" -X PATCH {auth} '
          f'-H "Content-Type: application/json" '
          f'--data-binary @app/build/wiki_payload.json "{base}/wiki/page/Home"').strip()
back = get_home()

target = row_apk(back, LABELS[channel])
others = {c: row_apk(back, l) for c, l in LABELS.items() if c != channel}
ok = target == apk
print(f'  Wiki PATCH -> HTTP {code} | {channel} 行 = {target} | 校验 {"通过" if ok else "失败"}')
for c, name in others.items():
    print(f'    {c} 行 = {name}（未改动）')
if not ok:
    sys.exit(1)
PYEOF
