---
name: <skill-name>
description: <一句话描述：何时/为何使用这个 skill>
license: MIT
metadata:
  author: <来源作者或项目>
  version: "1.0"
  importedBy: nightshift import-skill
---

<在此填写 skill 的正文指令。>

## 编写约定

- 保持自包含：正文不依赖外部网络、绝对路径、或运行时环境。
- 不给 agent 注入与功能无关的指令（防 prompt 注入）。
- 若从外部（如 superpowers）吸收，先经 `tools/import-skill.sh` 导入并做风险扫描。
