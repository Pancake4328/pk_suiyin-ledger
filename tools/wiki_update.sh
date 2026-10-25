#!/usr/bin/env bash
# 三十四期 F5：更新 Gitea Wiki 首页的版本行 / 下载行 / 期次描述（入仓版，替代已退役的 ~/update_wiki.sh）
#
# 用法：tools/wiki_update.sh <版本带渠道，如 v1.5.9-alpha> <期次描述，如 三十四期：…>
# 行为：读 Home 页 → 替换版本/附件名/期次 → PATCH → **回读校验**（含新版本才算成功）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

V="${1:-}"; DESC="${2:-}"
[ -n "$V" ] && [ -n "$DESC" ] || {
  echo "用法: tools/wiki_update.sh <版本，如 v1.5.9-alpha> <期次描述>" >&2; exit 2; }

python3 - "$V" "$DESC" <<'PY'
import base64, json, re, subprocess, sys

ver, desc = sys.argv[1], sys.argv[2]

def sh(cmd):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True).stdout

url = sh('git remote get-url origin').strip()
user = re.sub(r'.*://([^:]+):[^@]+@.*', r'\1', url)
password = re.sub(r'.*://[^:]+:([^@]+)@.*', r'\1', url)
host = re.sub(r'.*://[^@]+@([^/]+)/.*', r'\1', url)
slug = re.sub(r'\.git$', '', url)
slug = re.sub(r'.*/([^/]+/[^/]+)$', r'\1', slug)
auth = f'-u "{user}:{password}"' 
base = f'http://{host}/api/v1/repos/{slug}'

def get_home():
    raw = sh(f'curl -s {auth} "{base}/wiki/page/Home"')
    return base64.b64decode(json.loads(raw)['content_base64']).decode('utf-8')

old = get_home()
new = old
new = re.sub(r'内测版最新 `v\d+\.\d+\.\d+(?:-alpha)?`', f'内测版最新 `{ver}`', new)
new = re.sub(r'suiyin-ledger-v\d+\.\d+\.\d+(?:-alpha)?\.apk', f'suiyin-ledger-{ver}.apk', new)
new = re.sub(r'（(?:二十[七八九]|三十|三十一|三十二|三十三|三十四)期：[^）]*）', f'（{desc}）', new)

if new == old:
    print('  Wiki 无变化（版本行/下载行/期次描述均已是目标值）')
    sys.exit(0)

payload = {
    'title': 'Home',
    'content_base64': base64.b64encode(new.encode()).decode(),
    'message': f'wiki: 内测版更新至 {ver}',
}
open('app/build/wiki_payload.json', 'w', encoding='utf-8').write(json.dumps(payload, ensure_ascii=False))
code = sh(f'curl -s -o /dev/null -w "%{{http_code}}" -X PATCH '
          f'{auth} -H "Content-Type: application/json" '
          f'--data-binary @app/build/wiki_payload.json "{base}/wiki/page/Home"').strip()
back = get_home()
print(f'  Wiki PATCH -> HTTP {code} | 回读含 {ver}: {ver in back}')
if ver not in back:
    sys.exit(1)
PY
