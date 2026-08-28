# Nightshift 进化宪法（EVOLUTION.md）

本文件定义 Nightshift **自主进化**的规则：能进化什么、不能进化什么、必须通过哪些门禁。
进化 = 修改框架自身（prompt / 脚本 / 模板 / skill / spec），目标是让框架随外部能力
（superpowers 等 skill、agent 工具能力）持续增强。

> 一句话原则：**进化是受控变更，不是自由改写。** 每次进化必须过四道门禁，合入权在人工。

---

## 一、可进化对象

| 对象 | 位置 | 例子 |
|------|------|------|
| Prompt | `prompts/*.md` | 改进任务拆解、错误恢复、上下文管理 |
| 脚本 | `nightly.sh` / `nightshift-daemon` / `nightshift` / `init-project.sh` | 修 bug、加功能 |
| Agent 适配 | `agents/*.sh` | 新增 agent、改权限参数 |
| 模板/Spec | `templates/*` | 改进 spec 模板、NIGHTSHIFT 模板 |
| Skill | `.opencode/skills/*`、`agents/README.md` | 吸收外部 skill（superpowers 等）→ 改写成 Nightshift 格式 |

## 二、禁区（安全关键路径，需双重人工 review，agent 不得自行合入）

- `.github/workflows/ci.yml`、`tests/smoke.sh`、`tests/trial.sh`、`.shellcheckrc`
- `EVOLUTION.md`（本文件）
- 未来的 `nightshift evolve` 命令本身
- 运行中的部署副本（如 `/opt/nightshift/`）—— 只读，绝不直接改

**为什么禁区**：门禁脚本是「检查进化的进化」，若被进化改坏，将失去检测能力。
因此这些文件的变更必须由人工发起并双重 review。

## 三、四道门禁（每次进化必须全部通过）

```
① 隔离      在 evolve/<change-name> 分支上进行，绝不直接改 main
② 自动验证  bash -n + shellcheck + tests/smoke.sh + tests/trial.sh（受控试跑）
③ 人工审批  PR review / git merge --no-ff（合入权在人）
④ 回滚点    合入后打 tag evolve-<date>-<name>，可 git revert / reset 回滚
```

## 四、最小变更单元

- 一次进化只改**一个关注点**（一个 prompt 改进 / 一个脚本 bug / 一个 skill 导入）。
- 提交信息沿用 daemon 三字段格式：`Decision` / `Files` / `Next`。

## 五、进化工具（evolve.sh）

进化工作流由 `evolve.sh` 封装，降低手工拼命令出错率：

```bash
./evolve.sh propose <name>   # ① 建 evolve/<name> 分支 + OpenSpec change 骨架
./evolve.sh verify  <name>   # ② 跑自动验证（bash -n/shellcheck/smoke/trial）
./evolve.sh submit  <name>   # ③ 生成 review.md + 提交 + 提示人工 approve
./evolve.sh status  <name>   # 查看进度
./evolve.sh rollback         # 查看回滚 tag 与撤销指引
```

`verify` 内部强校验：四项验证全绿才算通过（本地缺 flock/timeout 时 trial 跳过，以 CI 为准）。

## 六、外部 skill 吸收流程

当从外部（如 superpowers）吸收一个能力时：

1. 用 `tools/import-skill.sh <src> <name>` 导入到 `.opencode/skills/<name>/SKILL.md`，
   脚本会自动做风险扫描（网络/URL、危险命令、绝对路径）——**只告警，不自动删除**。
2. 人工通读导入后的 SKILL.md，**移除**不可信指令/网络依赖/绝对路径（防 prompt 注入）。
3. 在 OpenSpec change 里写清「来源 + 用途 + 改写点」。
4. 走 `evolve.sh verify` + `submit` 的常规四道门禁，人工 approve 后合入。

## 七、部署同步

进化合入 `main` 后，部署副本需同步：

```bash
# 在生产服务器上
cd /opt/nightshift && git pull origin main
```

部署副本永远通过 git 更新，**不要**直接在 `/opt/nightshift/` 手工改文件。

## 六、部署同步

进化合入 `main` 后，部署副本需同步：

```bash
# 在生产服务器上
cd /opt/nightshift && git pull origin main
```

部署副本永远通过 git 更新，**不要**直接在 `/opt/nightshift/` 手工改文件。
