# Claude Code 项目记忆

<!-- Nightshift：本文件是 Claude Code 的项目记忆文件，等价于 opencode.jsonc 的角色。
     Nightshift 的实际指令由 main-session.md 通过 `claude -p` 注入；本文件仅承载
     Claude Code 特定的约定。 -->

## 权限模型

- Nightshift 以 `--dangerously-skip-permissions` 运行（无人值守），权限由框架的
  「项目目录锁 + prompt 硬约束 + `.nightshift/safety.bundle` 快照」兜底。
- 所有文件操作限制在项目目录内；禁止读写项目目录外的路径。
- 禁止执行 `sudo`、`rm -rf /`、`rm -rf .`、`mkfs`、`shutdown`、`reboot`、
  `git push --force`、`git branch -D` 等危险命令。

## 子 agent 工具

- 派发子 agent 使用 `Task` 工具。

## 上下文管理

- 分批读取 `specs/`，不要一次性读入全部 spec 文件。
- 主会话只做调度，任务实现派发给子 agent（独立上下文）。
