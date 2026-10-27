# tools · 发布与运维脚本（三十四期 F5）

> 原 `~/release_channel.sh`、`~/update_wiki.sh` 随双角色退役（在工作区外、命令禁用）。
> 本目录是**入仓版**：可在任何检出里直接跑，凭据从 `git remote get-url origin` 解析（不落盘）。

## 一、发布（三渠道）

```bash
# 演练（只打印步骤，不构建/不打 tag/不建 Release）
tools/release.sh alpha 1.5.9 docs/发布说明-v1.5.9-alpha.md --dry-run

# 真发（必须先合到 main，且 pubspec 版本 = 参数版本）
tools/release.sh alpha 1.5.9 docs/发布说明-v1.5.9-alpha.md
# 公测 / 正式
tools/release.sh beta  1.5.9 docs/发布说明-v1.5.9-beta.md
tools/release.sh prod  1.5.9 docs/发布说明-v1.5.9.md
```

做的事（严格按序，任一步失败即停）：
1. 前置检查：分支必须是 `main`、`pubspec.version` 与参数一致、说明文件存在；
2. 渠道切换：调用仓库内 `./release_channel.sh <渠道>`（构建前把渠道源文件复制为生效文件）；
3. 构建：`flutter build apk --flavor <渠道>` + `flutter build web` 并打包 zip；
4. tag：`v<版本>[-alpha|-beta]`，同名 tag 已存在则 `-f` 覆盖并强推；
5. Release：Gitea API 建 Release（同名先删，重试 3 次）+ 上传 APK / Web 两个附件；
6. **校验**：回读附件字节数，与本地文件比对（不一致即失败）；
7. 恢复工作区：`changelog.dart` / `channel_config.dart` / `pubspec.lock` 还原（trap 保证异常也恢复）。

注意事项：
- 发布说明正文**禁止反引号**（会被 shell 当命令替换）；
- 附件命名：`suiyin-ledger-v<版本>[-渠道].apk`、`suiyin-ledger-web-v<版本>[-渠道].zip`；
- 临时产物写仓库内 `app/build/`（不写 `/tmp`，符合工作区边界）。

## 二、Wiki 同步

```bash
# 内测版（渠道可省略，按版本后缀自动推断）
tools/wiki_update.sh v1.6.1-alpha "三十六期：…"
# 公测版 / 正式版（显式指定渠道，或按后缀自动推断）
tools/wiki_update.sh v1.6.1-beta "三十六期：…" beta
tools/wiki_update.sh v1.6.1 "三十六期：…" prod
```

行为：读 `Home` → **只改该渠道那一行**的 APK 附件名 + 对应版本行（正式版还会改「当前版本」行）→ PATCH → **回读校验**
（目标行不是该版本、或其它渠道行被误改都会失败退出）。

> 三十六期 F3 修正：早期版本用全局正则替换 APK 名，会把「正式版」行的附件名也改成 alpha 名（已踩坑，已修并加回读校验）。

## 三、合并前自检（三十四期复盘后新增，必跑）

```bash
tools/check_branch_base.sh feat/p35-F1-something
# ✓ 可合入 main（基点 = main 头，领先 N 个提交）→ 才能合
```

检查内容：分支存在 / 尚未合入 / ★ **分叉点 == main 当前头** / 领先 ≥1 提交。
不通过时的退出码：`2` 参数错、`3` 分支不存在或即基线、`4` 已合入（分支已是基线祖先，无需再合）、`5` **从旧基点拉的分支**、`6` 无新增提交（含刚建的空分支）。

> 判定顺序很重要：**已合入优先于"无新增提交"**——`--no-ff` 合并后分支相对基线必然 0 领先，
> 若不先判祖先关系，会把"已合入"误报成"还没开始写"（本工具首版就有这个缺陷，已修）。

> 为什么有这个检查：三十四期把 5 条功能分支都从同一个旧基点切出并批量合并，`git log --graph`
> 出现多条并行泳道与交叉线；历史各期基本 100% 串行阶梯。规则已写进交接文档 §1.3-6/9/10。

## 四、渠道生效文件切换（构建辅助）

```bash
./release_channel.sh alpha   # 只切换，不构建
```

发布完成后务必还原：
```bash
git checkout -- app/lib/src/data/changelog.dart app/lib/src/shared/channel_config.dart app/pubspec.lock
```
