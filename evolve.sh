#!/bin/bash
# evolve.sh — gated evolution workflow helper for the Nightshift framework repo.
# Encapsulates the four gates from EVOLUTION.md so the agent (or human) doesn't
# hand-assemble git + openspec + test commands.
#
# Usage:
#   evolve.sh propose <name>   create evolve/<name> branch + OpenSpec change skeleton
#   evolve.sh verify  [name]   run the auto-verification gates (bash -n/smoke/trial)
#   evolve.sh submit  [name]   generate review.md + commit + print push instructions
#   evolve.sh status  [name]   show working-tree + unpushed commits
#   evolve.sh rollback        show rollback tags and revert guidance

set -euo pipefail

FRAMEWORK_ROOT="$(dirname "$(readlink -f "$0")")"

usage() {
    cat <<'EOF'
Usage: evolve.sh <command> [name]

Commands:
  propose <name>   Create evolve/<name> branch + openspec change skeleton
  verify  [name]   Run auto-verification (bash -n + shellcheck + smoke + trial)
  submit  [name]   Generate review.md, commit, print human-approve steps
  status  [name]   Show working-tree status and unpushed commits
  rollback         Show rollback tags and revert guidance
EOF
    exit 0
}

require_framework_repo() {
    if [ ! -f "$FRAMEWORK_ROOT/prompts/main-session.md" ]; then
        echo "错误: evolve.sh 必须在 Nightshift 框架仓库内运行" >&2
        exit 1
    fi
    cd "$FRAMEWORK_ROOT"
}

current_evolve_name() {
    local br
    br=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
    case "$br" in
        evolve/*) echo "${br#evolve/}" ;;
        *) echo "" ;;
    esac
}

# resolve [name] -> change name (explicit arg wins, else derive from branch)
resolve_name() {
    local name="${1:-}"
    [ -n "$name" ] || name="$(current_evolve_name)"
    [ -n "$name" ] || { echo "错误: 无法确定进化名（请显式传入 <name>）" >&2; exit 1; }
    echo "$name"
}

cmd_propose() {
    local name="${1:-}"
    [ -n "$name" ] || { echo "用法: evolve.sh propose <name>"; exit 1; }
    require_framework_repo
    [ -z "$(git status --porcelain)" ] || { echo "错误: 工作区不干净，请先提交或 stash"; exit 1; }

    # ① 隔离分支
    git checkout -b "evolve/$name"

    # OpenSpec change 骨架
    local chdir="openspec/changes/$name"
    mkdir -p "$chdir"
    cat > "$chdir/proposal.md" <<EOF
# $name

## Why
（为什么要做这次进化）

## 来源
- [ ] 外部 skill（superpowers 等）
- [ ] 观察到的框架缺陷 / 重复假设
- [ ] agent 工具能力升级

## What Changes
（改了什么，一次只改一个关注点）

## 风险与门禁计划
- 影响范围：
- 验证方式：evolve.sh verify $name
- 回滚方式：git revert <merge-commit> 或 git reset --hard 上一 tag
EOF
    cat > "$chdir/tasks.md" <<EOF
# Tasks
- [ ] 实施进化改动
- [ ] 跑 evolve.sh verify $name
- [ ] 跑 evolve.sh submit $name
EOF
    echo "已创建进化分支 evolve/$name 与 openspec/changes/$name/"
    echo "下一步：在分支上实施改动 → evolve.sh verify $name"
}

cmd_verify() {
    local name
    name="$(resolve_name "${1:-}")"
    require_framework_repo

    # ① 隔离检查
    local br
    br=$(git rev-parse --abbrev-ref HEAD)
    case "$br" in
        evolve/*) ;;
        *) echo "错误: 当前分支 '$br' 不是 evolve/* 分支" >&2; exit 1 ;;
    esac

    echo "== ② 自动验证 =="
    bash -n nightly.sh nightshift nightshift-daemon init-project.sh evolve.sh agents/*.sh tools/*.sh tests/smoke.sh tests/trial.sh
    echo "bash -n: OK"

    if command -v shellcheck >/dev/null 2>&1; then
        shellcheck --severity=error nightly.sh nightshift nightshift-daemon init-project.sh evolve.sh agents/*.sh tools/*.sh tests/smoke.sh tests/trial.sh
        echo "shellcheck: OK"
    else
        echo "提示: shellcheck 未安装，本地跳过（CI 会跑）"
    fi

    bash tests/smoke.sh

    if command -v flock >/dev/null 2>&1 && command -v timeout >/dev/null 2>&1; then
        bash tests/trial.sh
    else
        echo "提示: 本机缺 flock/timeout，跳过 trial（CI ubuntu-latest 会跑）"
    fi

    echo "✅ 本地验证通过（trial 若跳过，请以 CI 结果为准）"
}

cmd_submit() {
    local name
    name="$(resolve_name "${1:-}")"
    require_framework_repo

    local br
    br=$(git rev-parse --abbrev-ref HEAD)
    case "$br" in
        evolve/*) ;;
        *) echo "错误: 当前分支 '$br' 不是 evolve/* 分支" >&2; exit 1 ;;
    esac

    # ③ 生成 review.md（供人工审批）
    local review="openspec/changes/$name/review.md"
    {
        echo "# Review: $name"
        echo ""
        echo "## 改动文件"
        git diff --stat main...HEAD 2>/dev/null || git diff --stat
        echo ""
        echo "## 验证结果"
        echo "- [ ] bash -n 通过"
        echo "- [ ] shellcheck --severity=error 通过（CI）"
        echo "- [ ] tests/smoke.sh 通过"
        echo "- [ ] tests/trial.sh 通过（CI）"
        echo ""
        echo "## 风险"
        echo "（待人工填写 / 审阅）"
    } > "$review"

    git add -A
    git commit -m "evolve: $name" 2>/dev/null && echo "已提交: evolve: $name" || echo "提示: 无改动可提交"

    echo ""
    echo "已生成 $review"
    echo "下一步："
    echo "  git push origin $br"
    echo "  然后请人工 review 并合入：git checkout main && git merge --no-ff $br"
}

cmd_status() {
    require_framework_repo
    local name="${1:-}"
    echo "== 分支: $(git rev-parse --abbrev-ref HEAD) =="
    git status --short
    echo ""
    echo "== 未推送提交 (main..HEAD) =="
    git log main..HEAD --oneline 2>/dev/null || true
    [ -n "$name" ] && echo "== openspec/changes/$name ==" && ls -1 "openspec/changes/$name" 2>/dev/null || true
}

cmd_rollback() {
    require_framework_repo
    echo "可用回滚 tag:"
    git tag -l 'evolve-*' | tail -20
    echo ""
    echo "回滚方式："
    echo "  git revert <merge-commit>          # 撤销合入，保留历史（推荐）"
    echo "  git reset --hard <上一 tag>        # 硬回滚（慎用）"
}

COMMAND="${1:-}"
shift || true
case "$COMMAND" in
    propose)  cmd_propose "$@" ;;
    verify)   cmd_verify "$@" ;;
    submit)   cmd_submit "$@" ;;
    status)   cmd_status "$@" ;;
    rollback) cmd_rollback "$@" ;;
    -h|--help|help) usage ;;
    *) usage ;;
esac
