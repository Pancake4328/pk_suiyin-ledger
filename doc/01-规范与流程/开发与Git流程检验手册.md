# 开发与 Git 流程检验手册

> ℹ️ **2026-10-25 更新**：执行者已由「Hermes 编排 + opencode 编码」双角色改为 **单 Agent `codeagent`**；分支命名 `feat|fix|perf|chore|docs/p<期>-F<n>-<desc>`；测试基线 **747** 项（143 个测试文件）；三渠道均已发 `v1.5.8`。完整规范见 `AI开发交接文档.md`。

---

> **用途**：把完整开发与 Git 流程摊开写清，供你逐项检验是否符合预期。
> **权威性**：本手册是 [`AI开发交接文档.md`](AI开发交接文档.md) 的**可检验视图**（同一套规则，这里额外给出「你怎么查」）；冲突时以交接文档为准，并请指出让我修正。
> **建立日期**：2026-09-16（第十九期开工前）

---

## 一、角色与身份（分离且可验证）

| 角色 | 谁 | Gitea 账号 | Git 提交作者 | 推送凭据 | 做什么 |
|---|---|---|---|---|---|
| **唯一执行者**（2026-10-25 起） | `codeagent` | `codeagent`（仓库 owner） | `codeagent <codeagent@gitea.local>` | 本地仓库 remote 内嵌凭据 | 侦察 / 排期 / **编码** / 自测 / 验收 / 合 dev·main / tag·Release / 文档同步 |
| （历史）编排者 | Hermes | `hermes` | `hermes <hermes@hermes.com>` | — | 已退役，仅历史提交留痕 |
| （历史）编码者 | opencode | `opencode` | `opencode <opencode@gitea.local>` | — | 已退役，仅历史提交留痕 |

**你怎么查**
```bash
cd /home/pancake/code/suiyin-ledger
git log -3 --pretty='%h | 作者:%an <%ae> | 提交者:%cn <%ce> | %s'
# 期望：2026-10-25 起的提交 = codeagent <codeagent@gitea.local>；更早的为 hermes / opencode（历史留痕）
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
| 合并方式 | 一律 `--no-ff`（保留 merge 记录）；★ **分支必须在提交图上形成分叉**——禁 squash / rebase / fast-forward 压平 |
| 分支来源 | ★ **永远从最新 main 切**（上一功能点合入 main 后，下一个功能点再拉新分支）；合并前必须 `tools/check_branch_base.sh <分支>` 返回 0 |
| 并行度 | ★ **一次只让一条功能分支处于在途/合并状态**；可并行写，但必须串行合；⛔ 禁止批量合并 |
| 文档分支 | ★ 同一批文档改动**只在一条** docs 分支上追加；⛔ 不开"分支上的分支"（等前一条合入 main 再开新的） |

**你怎么查**
```bash
git branch -a | grep p19            # 本期分支
git log --graph --oneline -15 main  # main 上的合并应成对出现（功能点一个 merge）
```

---

## 三、一个功能点的标准闭环（8 步，逐步可核验）

| 步 | 做什么 | 你能看到什么 | 你怎么核验 |
|---|---|---|---|
| ① | 从排期文档取**第一个**功能点，列出子步骤 / 规格 / 验收点 / 禁止项 | 我说明"开始 F1" | 排期文档 §三 的子步骤表 |
| ② | 从 main 切功能分支 → **分支内分 ≥3 次提交**（每步一次） | 我汇报每步 diff 摘要 | `git log --oneline origin/main..<分支>` |
| ③ | **在分支上自测**（analyze 零 + 相关/全量测试） | 我贴真实输出 | 见 §六 门控 |
| ④ | 汇报：分支名 + **各步提交哈希** + 自测结论 | 我逐条核对（diff 范围、删除行语义、测试） | `git show --stat <sha>` |
| ⑤ | 先跑 `tools/check_branch_base.sh <分支>`（基点 = main 头才通过）→ 把**该功能分支**合入 dev（`--no-ff`）→ push dev → **dev 上全量测试** | 我汇报检查结果与测试数 | `git log --oneline -3 dev` |
| ⑥ | **双复核**：工作区内 worktree 检出同一提交再跑一遍全量 | 我汇报两份结果一致 | `git -C /home/pancake/code/.tmp/verify log --oneline -1` |
| ⑦ | ❌ 失败 → **回滚 dev** + 在**原功能分支**纠错 → 重走 ⑤<br>✅ 通过 → **把该功能分支合入 main**（`--no-ff`）→ push main | 我汇报"F1 合入 main" | `git log -1 --pretty=%P main`（见下） |
| ⑧ | 下一个功能点：**再从 main 拉新分支**，回到 ② | — | — |

### ⭐ 最容易被做错的一步：合并方向

**规则**：合入 main 的必须是**那条功能分支本身**，**绝不是 `dev → main`**（dev 只是集成分支）。

**自检命令**（随时可查）：
```bash
git log -1 --pretty=%P main | tr ' ' '\n' | while read h; do git log -1 --oneline $h; done
# 期望：第一行 = 上一个 main 头；第二行 = 该功能分支的头（feat/p<期>-F<n>-… 的提交）
# 若第二行是 dev 的合并提交 → 说明用了 dev→main ✗（违规，请指出）
```

---

## 四、编码方式（2026-10-25 起：自己写）

| 项 | 做法 |
|---|---|
| 执行者 | 唯一 Agent `codeagent`（不再派发 opencode、不再由 Hermes 接手） |
| 编码入口 | 直接在功能分支上改代码；工作区固定 `/home/pancake/code/suiyin-ledger` |
| 粒度 | 一个功能点一条分支；分支内 **≥3 次分步提交**（带步号）；禁止把多个功能点塞一条分支 |
| 单步约束 | ≤300 行、**优先单文件**、改动范围不得扩散；关联必要改动单独成提交并说明理由 |
| 自检 | 每步：`flutter analyze` 零 issue + 相关测试；功能点收尾：全量 + 副本复跑 |
| 复核纪律 | **自己的代码也要逐行看 diff**（尤其"删了什么"），并逐条对照排期与用户口径 |
| 禁止 | 改任务外文件、提交时测试是红的、在 main 上直接改、工作区外读写 |

**你怎么查**
```bash
cd /home/pancake/code/suiyin-ledger
git branch --show-current        # 应为功能分支，不是 main
git log --oneline origin/main..HEAD   # 分步提交列表
```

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
| 2 | 测试 | `flutter test --concurrency=1` **全量通过**（当前基线 **747** 项） | `cd app && flutter test --concurrency=1` |
| 3 | **双复核** | 主工作区 + **工作区内** worktree 副本各跑一遍（防止"测了旧版本"） | `git -C /home/pancake/code/.tmp/verify rev-parse --short HEAD` 对齐 |
| 4 | 范围复核 | diff 与子步骤一致（**核对删除行语义**，不只看行数）；视觉类出渲染核对 | `git show HEAD -- <文件>` |

**退出码门控**：analyze / test 非零 → **禁止合并**（管道命令必须 `set -o pipefail` 或取 rc，避免"输出看着 OK 但其实是红的"）。
**构建门控**：发布类任务必须 **APK 与 Web 都构建**（历史出现过"APK 过、Web 挂"）。

---

## 七、回滚机制

```
dev 测试失败 →
  ① 记录合并前哈希：git log -1 dev
  ② 回滚：git reset --hard <合并前哈希> && git push --force origin dev
  ③ 在**原功能分支**上纠错（继续分步提交）
  ④ 重新合入 dev → 重测（回到 §三 ⑤）
```
- **纠错不新开分支**（避免"修 bug 的分支又在别处"✗）
- 若失败源于**范围扩散**（改了不该改的）→ 不打回 dev，直接在分支上收敛后重走流程
- 回滚只针对 **dev**；main 从不出现"测过再回滚"的中间态（未通过的功能点根本不合 main ✓）

---

## 八、发布流程

| 项 | 规则 |
|---|---|
| 版本号 | `app/pubspec.yaml` 的 `version: X.Y.Z+<构建号>`；**只进末尾第三位**（当前 `1.5.8+130` → 下一期 `1.5.9+131`） |
| 渠道 | **alpha（默认，未获明确要求只发 alpha）** / beta（公测，明确要求才发）/ prod（正式，明确要求才发）；三者是**独立 App**（包名后缀 `.alpha` / `.beta` / 无），互不覆盖 |
| 发布脚本 | ⚠️ **待在仓库内重建**（原 `~/release_channel.sh` 已随双角色退役）：构建 → 打 tag → 建 Release（重试 + RID 校验）→ 上传 APK + Web zip；详见交接文档 §10 技术债 #7 |
| tag | `vX.Y.Z-alpha` / `vX.Y.Z-beta` / `vX.Y.Z`；alpha/beta 标记为 **prerelease** |
| 附件命名 | `suiyin-ledger-vX.Y.Z[-渠道].apk`、`suiyin-ledger-web-vX.Y.Z[-渠道].zip` |
| 发布页内容 | 按场景撰写：**正式版 = 十节骨架**（关于应用/功能/安装/隐私/变化/质量/已知问题/文档/路线图/附件规范）；公测版 = 公测口径 + 已知问题；内测版 = 精简改动清单 |
| 交付方式 | **只发下载链接**（直链 + 发布页），不附文件 |
| 收尾同步 | Wiki 首页更新（版本/下载表/功能）；`模块功能对照现状.md`、交接文档 §0 快照、README 版本行 |
| 禁止 | 发布脚本正文里用反引号 ✗（会被 bash 当命令替换 → tag 已推但 Release 未建） |

**你怎么查**
```bash
# 最新 Release 与附件
curl -s -H "Authorization: token <你的token>" \
  "http://192.168.5.175:8418/api/v1/repos/codeagent/suiyin-ledger/releases?limit=3" | head -c 800
# 或直接看仓库 Releases 页 / Wiki 页
```

---

## 九、文档规范（与你交互的部分）

| 规则 | 内容 |
|---|---|
| 目录 | `doc/01-规范与流程`（开工必读）· `02-产品与现状`（单一事实来源）· `03-排期记录` · `04-归档`；根目录只留 `README.md` |
| 每期必产出 | 《N期改版排期.md》（逐条真根因 + 子步骤表 + 决策点 + 验收清单） |
| 每期收尾必做 | 同步 `02-产品与现状/模块功能对照现状.md` + 交接文档 §0 快照 + README 版本行 |
| 权威关系 | 排期文档 = 本期执行依据；现状文档 = 功能现状唯一来源（避免"清单类文档各自过期"✗） |

---

## 十、你的核验清单（建议逐项过一遍）

| # | 检查项 | 怎么看 | 期望结果 |
|---|---|---|---|
| 1 | 提交身份是否正确 | `git log -5 --pretty='%an <%ae>'` | 2026-10-25 起 = `codeagent <codeagent@gitea.local>`；更早的为 `hermes` / `opencode`（历史留痕） |
| 2 | 一个功能点是否一条分支 | `git branch -a \| grep p34` | 每个功能点一条 `feat/p34-F<n>-…` |
| 3 | 分支内是否 ≥3 次分步提交 | `git log --oneline origin/main..<分支>` | ≥3 条带步号的提交（`-1` `-2` `-3`） |
| 4 | 合并方向是否正确 | `git log -1 --pretty=%P main` | 第二个父提交 = **功能分支头**（不是 dev 头 ✗） |
| 5 | dev 是否只作集成测试 | `git log --oneline -5 dev` | 有 `merge feat/... -> dev（待 dev 验收）` 记录 |
| 6 | 是否跳过验收 | 我每步汇报里的 analyze/测试数 | **零 issue + 全量通过 + 双复核** |
| 7 | 分支是否被保留 | `git branch -a \| wc -l` | 只增不减（本期结束时 ≥ 上期数量） |
| 8 | 版本号与 tag 是否对得上 | `grep '^version:' app/pubspec.yaml` + Releases 页 | 版本号 = tag 去 `v` 前缀 |
| 9 | 附件命名与渠道 | Releases 页附件名 | `suiyin-ledger[-web]-vX.Y.Z[-alpha].apk/.zip` |
| 10 | 发布页是否分场景 | 三个 Release 的正文 | 正式版十节；公测版公测口径；内测版精简 |
| 11 | Wiki 是否同步 | `/codeagent/suiyin-ledger/wiki` | 版本、下载表、功能一览与最新发布一致 |
| 12 | 现状文档是否更新 | `doc/02-产品与现状/模块功能对照现状.md` 头部 | 基线 = 当前 main / 最新 Release |
| 13 | 有无"直改 main" | `git log --first-parent --oneline -20 main` | 每笔都是 merge（无裸 commit 直接落在 main） |
| 14 | 分支是否在图上形成分叉 | `git log --graph --oneline -20 main` | 每条功能分支都能看到**分叉 + merge 提交（两个父）**；无 squash/FF 压平痕迹 |
| 15 | **分叉点是否 = 合入时 main 头** | `tools/check_branch_base.sh <分支>` | 输出 `✓ 可合入`；若报"从旧基点拉分支"则该功能点违规（三十四期就是这么出现并行泳道的） |
| 16 | 是否批量合并 | `git log --first-parent --oneline -15 main` | 合并应当**逐个**发生（做完一个合一个），不是攒到最后连着一串 |
| 17 | 文档分支是否嵌套 | `git log --format='%P' -1 <docs 分支合并提交>` + 看该分支的父链 | docs 分支的基点是 main 头，**不是另一条 docs 分支的头** |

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
| 2026-10-25 | 双角色（Hermes + opencode）随交接退役 | 改为**单 Agent `codeagent`**：编码/验收/合并/发布/文档全包，门槛不减；工作区收敛到 `/home/pancake/code/suiyin-ledger` ✓ |
| 2026-10-26 | 合并前置自检的**测试用例**用 `git stash` + `checkout` 造分支 ✗ | 与真实贮藏互相弹出（dev 全量测试期间实际发生）→ 改用 `git commit-tree` 造提交（零工作区副作用），并在 §11 踩坑补两条；原分支不二次合并，另开 `fix/p35-guard-test-safety` ✓ |
| 2026-10-26 | **三十四期把 5 条功能分支从同一旧基点切出，并批量合 main** ✗ —— `git log --graph` 呈扇形 + 交叉线（历史各期基本 100% 串行阶梯：十九期 5/5、二十九期 9/9、三十三期 12/14；本期仅 3/11） | 用户当场指出 → 规则补「严格串行 + 禁止批量合并 + 同一功能点只合一次」；新增机械自检 `tools/check_branch_base.sh`（分叉点 ≠ main 头即拒绝合并）✓ |
| 2026-09-15 | 发布正式版时被网关重启打断（tag 未推、Release 未建） | 只读核查定位缺口 → 快路径补齐（复用已构建 APK）✓ Release 109 |

---

## 十三、下一期（三十四期）将如何执行（预告）

以用户新反馈为例，你会看到：

1. 我发一句话：「收到 N 条，出《三十四期改版排期》」→ 排期文档入库（需求原文 / 依赖顺序 / 逐条根因 / 功能点拆分 / 决策点 / 验收 / 风险）→ 你拍板。
2. 每个功能点：我从 main 拉分支 → 分步提交（每步自测）→ 汇报分支/哈希/测试数 → 合 dev 全量测试 → 副本复跑 → 该功能分支合 main。
3. 全部功能点完成后：bump 版本（`1.5.8+130 → 1.5.9+131`）→ 渠道日志 → 文档同步 → **发 alpha**（发布脚本需先按技术债 #7 重建）→ 给你下载链接与落地对照表。
4. 三十四期必修项：`app/test/version_info_test.dart` 脆弱耦合改造（你 2026-09-28 明确要求）。

> 期间**不需要你回话**（除非我核验失败 / 需要 sudo / 需要产品决策）。你在任何时候都可以用 §十 的清单抽查。
