# Nightshift Agent Adapters

`nightly.sh` 和 `nightshift-daemon` 通过这里的适配脚本调用 AI 编码代理，
从而让同一套框架可切换不同的 agent 工具。

## 如何选择 agent

1. 项目级：编辑 `<project>/.nightshift/config`，设置 `AGENT=opencode` 或 `AGENT=claude`。
2. 框架级：设置环境变量 `NIGHTSHIFT_AGENT=claude`（优先级最高，覆盖项目配置）。
3. 默认：`opencode`。

## 适配接口

每个适配脚本 `agents/<name>.sh` 由框架 `source` 加载，需实现以下函数：

| 函数 | 说明 |
|------|------|
| `agent_name()` | 返回 agent 名称（用于日志与提示） |
| `agent_check()` | 预检：agent 可执行文件是否在 PATH，`0`=可用，非零=不可用 |
| `agent_run <prompt> <dir> <model> [timeout_s]` | 非交互执行一次主会话；返回 agent 的退出码（`timeout` 时返回 `124`） |
| `agent_subagent_tool()` | 返回子 agent 派发工具名（opencode=`task`，Claude Code=`Task`） |
| `agent_config_template()` | 返回该 agent 的项目配置模板文件名 |

## 新增一个 agent

1. 复制 `opencode.sh` 或 `claude.sh` 为 `agents/<name>.sh`。
2. 实现上述 5 个函数：
   - 非交互模式：opencode 用 `opencode run`，Claude Code 用 `claude -p`。
   - 权限模型：无人值守场景需「跳过交互确认」的对应参数（见 `claude.sh` 注释）。
3. 在 `templates/` 下补充该 agent 的项目配置模板（如 `CLAUDE.md`）。
4. 在 `init-project.sh` 的配置模板复制逻辑中登记该模板。

## 安全约定

- 适配器统一采用「事后兜底」信任模型：跳过 agent 的交互式权限确认，靠框架的
  目录锁 + prompt 硬约束 + `.nightshift/safety.bundle` 兜底（与 opencode 的
  `"*": "allow"` + 黑名单一致）。
- 如需收紧权限（白名单模式），在对应适配脚本里改用该 agent 的白名单参数。
