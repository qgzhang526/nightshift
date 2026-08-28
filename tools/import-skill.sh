#!/bin/bash
# import-skill.sh — 把外部 skill 导入为 Nightshift 的 .opencode/skills/<name>/SKILL.md
# 导入时做「风险扫描」：只告警、不自动删除，最终由人工 review 决定（防 prompt 注入）。
#
# 用法: tools/import-skill.sh <src-skill-dir-or-file> <name>

set -euo pipefail

SRC="${1:-}"
NAME="${2:-}"
if [ -z "$SRC" ] || [ -z "$NAME" ]; then
    echo "用法: tools/import-skill.sh <src-skill-dir-or-file> <name>" >&2
    exit 1
fi

# 定位源 SKILL.md
if [ -d "$SRC" ]; then
    SRC_FILE="$SRC/SKILL.md"
elif [ -f "$SRC" ]; then
    SRC_FILE="$SRC"
else
    echo "错误: 源 '$SRC' 不存在" >&2
    exit 1
fi
[ -f "$SRC_FILE" ] || { echo "错误: 未找到 '$SRC_FILE'" >&2; exit 1; }

DEST=".opencode/skills/$NAME"
mkdir -p "$DEST"
cp "$SRC_FILE" "$DEST/SKILL.md"
echo "已复制 → $DEST/SKILL.md"

# 风险扫描（只告警）
echo ""
echo "== 风险扫描 =="
found=0

if grep -nEi 'curl|wget|http://|https://' "$DEST/SKILL.md" 2>/dev/null; then
    echo "⚠ 以上行含网络/URL 引用，请确认是否需要"
    found=1
fi

if grep -nE 'rm -rf|sudo |su |chmod -R|chown -R|mkfs|shutdown |reboot ' "$DEST/SKILL.md" 2>/dev/null; then
    echo "⚠ 以上行含危险命令，请确认是否属于本 skill 功能"
    found=1
fi

if grep -nE '/home/|/Users/|/etc/|/opt/|/var/|/tmp/|^[A-Za-z]:[\\/]' "$DEST/SKILL.md" 2>/dev/null; then
    echo "⚠ 以上行含绝对路径，请改为相对路径或环境变量"
    found=1
fi

[ "$found" -eq 0 ] && echo "未发现明显风险（仍建议人工通读一遍）"

echo ""
echo "下一步：人工 review $DEST/SKILL.md → 无注入后走 evolve.sh 流程合入"
