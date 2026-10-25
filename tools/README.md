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
tools/wiki_update.sh v1.5.9-alpha "三十四期：预算周期滚动 · 卡面压缩 · 周期编辑器统一 · 发布工具入库"
```

行为：读 `Home` → 替换「内测版最新」版本行、APK 附件名、期次描述 → PATCH → **回读校验**（不含新版本则失败退出）。

## 三、渠道生效文件切换（构建辅助）

```bash
./release_channel.sh alpha   # 只切换，不构建
```

发布完成后务必还原：
```bash
git checkout -- app/lib/src/data/changelog.dart app/lib/src/shared/channel_config.dart app/pubspec.lock
```
