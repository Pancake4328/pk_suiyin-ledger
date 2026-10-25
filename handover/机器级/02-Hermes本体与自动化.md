# 02 · Hermes 本体与自动化（历史）

> ⚠️ **2026-10-25**：Hermes **仍在运行且与本项目并存**（用户要求"不碰旧实例，并行"），但**已不再接手本项目**（编码/验收/合并/发布/文档全部由 `codeagent` 承担）。以下为 Hermes 运维记录，**仅当需要维护旧实例时参考**；本项目工作**不依赖**这些服务。
>
> 2026-09-10 快照。若重装 Hermes（snap），本节为恢复重点。

## 2.1 安装形态
- 主目录 `~/.hermes/`（config.yaml、.env、auth.json、cron/、gateway*、skills/、sessions/、memories/、profiles/）。
- 模型：DeepSeek（deepseek-v4-flash，API key 在 ~/.hermes/.env `DEEPSEEK_API_KEY`）。
- 网关服务：用户级 systemd `hermes-gateway.service`（snap 内 daemon，QQ 通道）。

## 2.2 QQ 通道（bot 1 = default profile）
- QQ bot 凭据在 **~/.hermes/.env 环境变量**：`QQ_APP_ID`（[REDACTED-QQ-APPID]）、`QQ_CLIENT_SECRET`、`QQ_ALLOW_ALL_USERS=false`、`QQ_ALLOWED_USERS=[REDACTED-QQ-OPENID]`（用户 QQ openid）、`QQBOT_HOME_CHANNEL` 同。
- 平台：QQ 开放平台机器人（官方 bot，非协议号）；DM 即用户与本 bot 的会话。
- 用户侧聊天无 / 命令按钮（QQ 无原生审批按钮——审批靠文本回复 允许/继续/同意；approvals.mode 已设 off）。

## 2.3 常驻自动化
| 项 | 机制 | 关键点 |
|---|---|---|
| agent-daily 日报 | Hermes cron job `60380d2db30b`（0 4 * * * 北京 04:00，deliver=local，workdir ~/agent-daily） | 规则文件 ~/.hermes/scripts/agent-daily-prompt.md；汇总前一天→推 Gitea agent-daily 仓库。**2026-09-09 修复**：曾因模型配置漂移被安全跳过（unpinned）——已 `cronjob update` 固定 model=deepseek-v4-flash/provider=deepseek 并补跑成功（输出 ~/.hermes/cron/output/60380d2db30b/） |
| 网关看门狗 | OS crontab 每 2 分钟 ~/.hermes/scripts/gateway-watchdog.sh | 异常时 hermes gateway restart + hermes send 通知 QQ；心跳 ~/.hermes/.gateway-watchdog-heartbeat；日志 ~/.hermes/gateway-watchdog.log；**多次历史断连均被它救回** |

## 2.4 Profile 机制（本机实操要点）
- CLI：`hermes profile {list,use,create,delete,...}`；`hermes profile create <名> --clone`（复制 config/.env/SOUL/skills——.env 含 QQ 凭据需**手工替换为新 bot 值**）。
- 每 profile 独立：memories/skills/cron/sessions/config/.env；独立网关服务 `hermes-gateway-<profile>.service`。
- `hermes gateway list` 显示各 profile 网关状态；default 网关 PID 39134（常驻）。
- **已知坑**：profile 网关服务 ExecStart 若带 `--profile <名>` 参数会崩溃（ModuleNotFoundError）——应去掉该参数、靠 `HERMES_HOME=~/.hermes/profiles/<名>` 定向（default 服务同款形态可跑）。
- 网关进程内执行 `systemctl restart hermes-gateway*` 被 Hermes 拦截（SIGTERM 自伤）——需外部 shell（OS crontab 一次性脚本 / 看门狗同款机制）。

## 2.5 其他 CLI 备忘
- `hermes cron list`（看作业）；cronjob 工具调 create/update 易丢字段——用 `hermes cron` CLI 或工具只带必要字段。
- `hermes send`：发消息到 qqbot 目标（[REDACTED-QQ-OPENID]）；watchdog 用它告警。
- `hermes gateway status/list/restart`；`hermes chat`、`hermes profile use`（sticky 切换）、`hermes memory`、`hermes skills`、`hermes sessions`。
- hermes 文档站 VM 内不可达（404）——用 `hermes <子命令> --help` 当权威。

## 2.6 网关断连史（参考：机器重启/网络抖动）
- 历史多次：gateway=running 但 qq=disconnected/retrying → 看门狗重启恢复（日志 ~/.hermes/gateway-watchdog.log 每 2 分钟一轮）。
- 根因多为：宿主机/网络抖动、桌面未登录导致服务未起、QQ 平台侧事件连接失效。
