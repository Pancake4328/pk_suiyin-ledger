# 开发与 Git 流程检验手册

> ℹ️ **2026-09-30 更新**：分支命名已统一为 `feat|fix|perf|chore|docs/p<期>-F<n>-<desc>`；测试基线当前 **747** 项；三渠道均已发 `v1.5.8`。完整规范见 `AI开发交接文档.md`。

---

> **用途**：把「Hermes（编排者） + opencode（编码者）」的完整开发与 Git 流程摊开写清，供你逐项检验是否符合预期。
> **权威性**：本手册是《项目开发约束与流程》与《记账软件Git版本控制规范》的**可检验视图**（同一套规则，这里额外给出「你怎么查」）；两者冲突时以那两份规范为准，并请指出让我修正。
> **建立日期**：2026-09-16（第十九期开工前）

---

## 一、角色与身份（分离且可验证）

| 角色 | 谁 | Gitea 账号 | Git 提交作者 | 推送凭据 | 做什么 |
|---|---|---|---|---|---|
| **编排者** | Hermes | `hermes`（仓库 owner） | `hermes <hermes@hermes.com>` | 本地仓库 remote 内的 token（scope `write:repository`） | 出排期文档、写任务 Prompt、**逐会话复核**、合 dev/main、打 tag、发 Release、文档同步 |
| **编码者** | opencode | `opencode`（仓库协作者，写权限） | `opencode <opencode@gitea.local>` | 由 `run_opencode.sh` 注入（**仅该进程生效**，不外泄） | 在功能分支上分步写代码、提交、推分支、分支内自测 |

**你怎么查**
```bash
cd ~/suiyin-ledger
git log -3 --pretty='%h | 作者:%an <%ae> | 提交者:%cn <%ce> | %s'
# 期望：编排者的提交 = hermes <hermes@hermes.com>；opencode 的提交 = opencode <opencode@gitea.local>
```
Gitea 网页上，提交应能**归属到账号**（显示头像/昵称而非裸邮箱）。

---

## 二、分支模型与命名

```
main  ← 唯一发布基线（只接受「验收通过的功能分支」合入；不直接改）
 ├ dev  ← 集成分支（只做集成测试；测试失败即回滚；**不是 main 的来源**）
 └ feat/p<期号>-F<功能点号>-<英文短描述>   ← 一个功能点一条，从 main 切
    fix/…  docs/…  chore/…（同样带期号）
```

| 规则 | 说明 |
|---|---|
| 分支粒度 | **一个功能点 = 一条分支**（该功能点的多个子步骤都提交在这条分支内） |
| 命名 | `feat/p<期>-F<n>-running-balance`；修复类 `fix/p19-F5-floating-nav` |
| 保留 | **合并后一律保留**（本地 + 远端），完整可追溯，不删除 |
| 合并方式 | 一律 `--no-ff`（保留 merge 记录） |
| 分支来源 | **永远从最新 main 切**（上一功能点合入 main 后，下一个功能点再拉新分支） |

**你怎么查**
```bash
git branch -a | grep p19            # 本期分支
git log --graph --oneline -15 main  # main 上的合并应成对出现（功能点一个 merge）
```

---

## 三、一个功能点的标准闭环（8 步，逐步可核验）

| 步 | 谁 | 做什么 | 你能看到什么 | 你怎么核验 |
|---|---|---|---|---|
| ① | 我 | 从排期文档取**第一个**功能点，写任务 Prompt（含子步骤拆分、规格、验收点、禁止项） | 我在聊天里说明"开始 F1" | 排期文档 §三 的子步骤表 |
| ② | opencode | 从 main 切功能分支 → **分支内分 ≥3 次提交**（每步一次会话） | 我逐步汇报每步的 diff 摘要 | `git log --oneline origin/main..feat/p<期>-F<n>-…` |
| ③ | opencode | **在分支上自测**（analyze 零 + 相关测试） | 我转述并**独立重跑**结果 | 见 §六 门控 |
| ④ | opencode→我 | 回报：分支名 + **各步提交哈希清单** + 自测结论 | 我逐条核对（diff 范围、删除行语义、analyze、测试） | `git show --stat <sha>` |
| ⑤ | 我 | 把**该功能分支**合入 dev（`--no-ff`）→ push dev → **dev 上全量测试** | 我汇报测试数 | `git log --oneline -3 dev` |
| ⑥ | 我 | **双复核**：在 `~/bk-test` 副本检出同一提交再跑一遍全量 | 我汇报两份结果一致 | `git -C ~/bk-test log --oneline -1` |
| ⑦ | 我 | ❌ 失败 → **回滚 dev** + 让 opencode **在原功能分支**纠错 → 重走 ⑤<br>✅ 通过 → **把该功能分支合入 main**（`--no-ff`）→ push main | 我汇报"F1 合入 main" | `git log -1 --pretty=%P main`（见下） |
| ⑧ | 我 | 下一个功能点：**再从 main 拉新分支**，回到 ② | — | — |

### ⭐ 最容易被做错的一步：合并方向

**规则**：合入 main 的必须是**那条功能分支本身**，**绝不是 `dev → main`**（dev 只是集成分支）。

**自检命令**（随时可查）：
```bash
git log -1 --pretty=%P main | tr ' ' '\n' | while read h; do git log -1 --oneline $h; done
# 期望：第一行 = 上一个 main 头；第二行 = 该功能分支的头（feat/p<期>-F<n>-… 的提交）
# 若第二行是 dev 的合并提交 → 说明用了 dev→main ✗（违规，请指出）
```

---

## 四、任务派发方式（opencode）

| 项 | 做法 |
|---|---|
| 派发入口 | `~/run_opencode.sh <prompt文件> <超时秒>`（非交互 `opencode run`） |
| 会话粒度 | **一个子步骤 = 一个会话**；**上一子步骤复核通过才派下一个**（禁止并批发 ✗） |
| Prompt 结构 | ①任务目标 ②只改哪个文件 ③**完整代码/精确替换内容**（不留开放项）④自测命令 ⑤**分步提交信息** ⑥禁止清单（禁探查、禁读 `~/.pub-cache`、禁改无关文件） |
| 后台派发 | 长会话一律 `background + notify_on_complete`（避免 180s 前台超时掐断） |
| 权限 | 脚本内置 `--auto`（否则它会在"访问仓库外路径"的权限询问上静默挂起 ✗） |
| 身份注入 | 脚本内注入 `opencode` 作者 + `remote.origin.pushurl` 覆盖（**仅该进程**，不影响我的推送） |
| 单步约束 | ≤300 行、**优先单文件**、改动范围不得扩散 |
| 复核纪律 | **opencode 自报一律不信** —— 我一律重跑 analyze/test 并逐行看 diff（含"删了什么"） |

**你怎么查**
```bash
ls -la ~/run_opencode.sh            # 派发脚本（可读取确认注入内容）
ps aux | grep "[o]pencode run"      # 当前是否有任务在跑（正常应 ≤1 个）
```

---

## 五、提交规范

| 规则 | 内容 |
|---|---|
| 格式 | `<type>(p<期号>-F<功能点号>-<步号>): 中文描述`，如 `fix(p19-F2-2): 账户选择后主动失焦` |
| type | `feat` / `fix` / `docs` / `test` / `chore` |
| 粒度 | **一个功能点分支内 ≥3 次分步提交**（每步一次会话、可单独 revert） |
| 定位/验证类子步骤 | 以文档结论体现（不强行造假提交 ✓） |
| 禁止 | `update`、`临时提交`、一次提交塞多个功能点、未复核就派下一步 |
| merge 信息 | `merge feat/p<期>-F<n>-…: 功能点验收通过 -> main` / `-> dev 测试` |

**你怎么查**
```bash
git log --oneline origin/main..feat/p<期>-F<n>-running-balance   # 该功能点的分步提交
git log --oneline -20 main                                    # 期内的提交与合并信息
```

---

## 六、验收门控（4 道，缺一不可）

| # | 门控 | 标准 | 命令 |
|---|---|---|---|
| 1 | 静态检查 | `flutter analyze` **零 issue（含 warning/info 级 lint）** | `cd app && flutter analyze` |
| 2 | 测试 | `flutter test --concurrency=1` **全量通过**（当前基线 246 项） | `cd app && flutter test --concurrency=1` |
| 3 | **双复核** | 主工作区 + `~/bk-test` 副本**各跑一遍**（防止"测了旧版本"） | `git -C ~/bk-test rev-parse --short HEAD` 对齐 |
| 4 | 范围复核 | diff 与子步骤一致（**核对删除行语义**，不只看行数）；视觉类出渲染核对 | `git show HEAD -- <文件>` |

**退出码门控**：analyze / test 非零 → **禁止合并**（管道命令必须 `set -o pipefail` 或取 rc，避免"输出看着 OK 但其实是红的"）。
**构建门控**：发布类任务必须 **APK 与 Web 都构建**（历史出现过"APK 过、Web 挂"）。

---

## 七、回滚机制

```
dev 测试失败 →
  ① 记录合并前哈希：git log -1 dev
  ② 回滚：git reset --hard <合并前哈希> && git push --force origin dev
  ③ 让 opencode 在**原功能分支**上纠错（继续分步提交）
  ④ 重新合入 dev → 重测（回到 §三 ⑤）
```
- **纠错不新开分支**（避免"修 bug 的分支又在别处"✗）
- 若失败源于**范围扩散**（改了不该改的）→ 不打回 dev，直接在分支上收敛后重走流程
- 回滚只针对 **dev**；main 从不出现"测过再回滚"的中间态（未通过的功能点根本不合 main ✓）

---

## 八、发布流程

| 项 | 规则 |
|---|---|
| 版本号 | `app/pubspec.yaml` 的 `version: X.Y.Z+<构建号>`；段内小版本递增（当前 `1.0.0+113` → 本期 `1.0.1+114`） |
| 渠道 | **alpha（默认，未获明确要求只发 alpha）** / beta（公测，明确要求才发）/ prod（正式，明确要求才发）；三者是**独立 App**（包名后缀 `.alpha` / `.beta` / 无），互不覆盖 |
| 发布脚本 | `~/release_channel.sh <alpha\|beta\|prod> <版本> <说明.md>`：构建 → 打 tag → 建 Release（3 次重试 + RID 校验）→ 上传 APK + Web zip |
| tag | `vX.Y.Z-alpha` / `vX.Y.Z-beta` / `vX.Y.Z`；alpha/beta 标记为 **prerelease** |
| 附件命名 | `suiyin-ledger-vX.Y.Z[-渠道].apk`、`suiyin-ledger-web-vX.Y.Z[-渠道].zip` |
| 发布页内容 | 按场景撰写：**正式版 = 十节骨架**（关于应用/功能/安装/隐私/变化/质量/已知问题/文档/路线图/附件规范）；公测版 = 公测口径 + 已知问题；内测版 = 精简改动清单 |
| 交付方式 | **只发下载链接**（直链 + 发布页），不附文件 |
| 收尾同步 | Wiki 首页更新（版本/下载表/功能）；`模块功能对照现状.md`、§8 快照、README 版本行 |
| 禁止 | 发布脚本正文里用反引号 ✗（会被 bash 当命令替换 → tag 已推但 Release 未建） |

**你怎么查**
```bash
# 最新 Release 与附件
curl -s -H "Authorization: token <你的token>" \
  "http://192.168.5.175:8418/api/v1/repos/hermes/suiyin-ledger/releases?limit=3" | head -c 800
# 或直接看仓库 Releases 页 / Wiki 页
```

---

## 九、文档规范（与你交互的部分）

| 规则 | 内容 |
|---|---|
| 目录 | `doc/01-规范与流程`（开工必读）· `02-产品与现状`（单一事实来源）· `03-排期记录` · `04-归档`；根目录只留 `README.md` |
| 每期必产出 | 《N期改版排期.md》（逐条真根因 + 子步骤表 + 决策点 + 验收清单） |
| 每期收尾必做 | 同步 `02-产品与现状/模块功能对照现状.md` + 规范 §8 快照 + README 版本行 |
| 权威关系 | 排期文档 = 本期执行依据；现状文档 = 功能现状唯一来源（避免"清单类文档各自过期"✗） |

---

## 十、你的核验清单（建议逐项过一遍）

| # | 检查项 | 怎么看 | 期望结果 |
|---|---|---|---|
| 1 | 提交作者是否分离 | `git log -5 --pretty='%an <%ae>'` | 编排者 = `hermes <hermes@hermes.com>`；编码者 = `opencode <opencode@gitea.local>` |
| 2 | 一个功能点是否一条分支 | `git branch -a \| grep p19` | 每个功能点一条 `feat/p19-F<n>-…` |
| 3 | 分支内是否 ≥3 次分步提交 | `git log --oneline origin/main..<分支>` | ≥3 条带步号的提交（`-1` `-2` `-3`） |
| 4 | 合并方向是否正确 | `git log -1 --pretty=%P main` | 第二个父提交 = **功能分支头**（不是 dev 头 ✗） |
| 5 | dev 是否只作集成测试 | `git log --oneline -5 dev` | 有 `merge feat/... -> dev（待 dev 验收）` 记录 |
| 6 | 是否跳过验收 | 我每步汇报里的 analyze/测试数 | **零 issue + 全量通过 + 双复核** |
| 7 | 分支是否被保留 | `git branch -a \| wc -l` | 只增不减（本期结束时 ≥ 上期数量） |
| 8 | 版本号与 tag 是否对得上 | `grep '^version:' app/pubspec.yaml` + Releases 页 | 版本号 = tag 去 `v` 前缀 |
| 9 | 附件命名与渠道 | Releases 页附件名 | `suiyin-ledger[-web]-vX.Y.Z[-alpha].apk/.zip` |
| 10 | 发布页是否分场景 | 三个 Release 的正文 | 正式版十节；公测版公测口径；内测版精简 |
| 11 | Wiki 是否同步 | `/hermes/suiyin-ledger/wiki` | 版本、下载表、功能一览与最新发布一致 |
| 12 | 现状文档是否更新 | `doc/02-产品与现状/模块功能对照现状.md` 头部 | 基线 = 当前 main / 最新 Release |
| 13 | 有无"直改 main" | `git log --first-parent --oneline -20 main` | 每笔都是 merge（无裸 commit 直接落在 main） |

> 发现任何一项不符 → 直接指出，我立即纠正并把该条写进规范防复发。

---

## 十一、本手册覆盖不到的、需要你拍板是否加严的点

| # | 可选加严 | 说明 | 现状 |
|---|---|---|---|
| 1 | Gitea **分支保护** | 禁直接推送 main/dev、禁删除（但需允许 `hermes` 推送与 dev 强推回滚） | 目前无保护（靠自律） |
| 2 | **PR 流程** | 功能分支合 main 前开 PR 留档，你可 review | 目前直接合（Gitea 会提示 PR 链接） |
| 3 | dev 测试频次 | A 每个功能点合 dev 后各跑一次（严格）／B 批量合入后跑一次 | 现在按 **A**（本期起严格执行） |
| 4 | 提交哈希对照 | 历史重写后旧哈希失效，已归档对照表 | `doc/04-归档/提交哈希对照表-20260916.md` |

---

## 十二、历史偏差与已修正记录（透明留痕）

| 时间 | 偏差 | 处置 |
|---|---|---|
| 十八期 | 我按「一个子步骤一条分支 + 期末批量合 dev + `dev→main`」执行 ✗ | 你当场校正 → 规范 §3/§4.1/§5.1/§6 全面改写；本期起按「一个功能点一条分支 + 逐功能点闭环 + 功能分支合 main」执行 ✓ |
| 2026-09-15 | 我的 git 邮箱是 `hermes@local` ✗（与 Gitea 账号 `hermes@hermes.com` 不一致 → 提交无账号归属） | 身份对齐 + `.mailmap` 归一 + **全库历史重写**（878 条归一，内容零变化，tree 哈希一致）✓ |
| 2026-09-15 | 环境变量泄漏导致我的推送一度走了 opencode 凭据 ✗ | 已清理并把该坑写进技能；后续一律 `env VAR=… cmd` 或同命令内 unset ✓ |
| 2026-09-15 | 发布正式版时被网关重启打断（tag 未推、Release 未建） | 只读核查定位缺口 → 快路径补齐（复用已构建 APK）✓ Release 109 |

---

## 十三、本期（十九期）将如何执行（预告）

以 **F1 逐笔余额** 为例，你会看到：

1. 我发一句话：「开始 F1，分支 `feat/p<期>-F<n>-running-balance`，子步骤 1/3」→ 派发会话
2. 会话 1 结束 → 我汇报「`test(p19-F1-1)` + diff 摘要 + analyze/测试结果」→ 核对通过才派会话 2
3. 三个子步骤都完成后 → 分支合 dev → 我汇报「dev 全量测试 246+N 项通过 + 副本复核通过」
4. → **该分支合 main** → 我汇报「F1 验收通过，已合 main（附父提交证据）」→ 再开始 F2
5. 五个功能点全部完成 → 版本 bump `1.0.1+114` → 文档同步 → **发 alpha** → 给你下载链接

> 期间**不需要你回话**（除非我核验失败/需要 sudo/需要产品决策）。你在任何时候都可以用 §十 的清单抽查。
