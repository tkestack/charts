#!/bin/bash
# ============================================================
# 开源 Grafana Dashboard 归一化脚本
#
# 背景：从 grafana.com 下载的 dashboard 通常通过模板变量
#   ${DS_PROMETHEUS} / ${ds_prometheus} 间接引用数据源，并带有
#   __inputs / __requires。这种形态依赖 import wizard，在
#   file-based provisioning 自动导入场景下：
#     1. __inputs 不会被消化；
#     2. templating 中 type=datasource 的变量 current 为空，
#        Grafana 会"猜"一个 prometheus 数据源，结果不可预测。
#
# 本脚本把 dashboard JSON 一次性 rewrite 成"环境无关 + uid 强绑定"
# 的形态，便于纯 provisioning 部署：
#   - 删除 __inputs / __requires
#   - 把所有 datasource.uid = "${xxx}" 改写为目标 uid（按 type 区分）
#   - 删除 templating 中 type=datasource 的变量条目
#
# 用法：
#   ./scripts/normalize_dashboard.sh <dashboard.json> [prometheus_uid]
#   ./scripts/normalize_dashboard.sh dashboards/                        # 批量处理目录
#   ./scripts/normalize_dashboard.sh --check dashboards/                # 仅校验，不写回
#
# 默认 uid 映射（与 templates/tpstelemetry-grafana.yaml 中的 datasources.yaml 对齐）：
#   prometheus  → prometheus
#   loki        → log-detail-clickhouse-uid
#   tempo       → trace-detail-clickhouse-uid
#   alertmanager→ alertmanager
# ============================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m'

PROM_UID="prometheus"
LOKI_UID="log-detail-clickhouse-uid"
TEMPO_UID="trace-detail-clickhouse-uid"
AM_UID="alertmanager"
CH_UID="e672fc00-bf0c-49ff-9008-eaa443228bd1"  # OpenTelemetry-ClickHouse

CHECK_ONLY=false
TARGETS=()

usage() {
    cat <<EOF
Usage: $0 [--check] <file.json|dir> [prometheus_uid]

Options:
  --check       Only report changes, do not modify files (exit 1 if changes needed)
  -h, --help    Show this help

Examples:
  $0 dashboards/adp-tcs-node.json
  $0 dashboards/adp-tcs-node.json my-prom-uid
  $0 dashboards/                   # batch mode
  $0 --check dashboards/           # CI-friendly verification
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --check)   CHECK_ONLY=true; shift ;;
        *)         TARGETS+=("$1"); shift ;;
    esac
done

if [ ${#TARGETS[@]} -eq 0 ]; then
    usage; exit 1
fi

# 第二个位置参数若提供，则覆盖 prometheus uid
if [ ${#TARGETS[@]} -ge 2 ] && [[ ! -e "${TARGETS[1]}" ]]; then
    PROM_UID="${TARGETS[1]}"
    TARGETS=("${TARGETS[0]}")
fi

# 依赖检查
if ! command -v jq >/dev/null 2>&1; then
    echo -e "${RED}Error: jq is required but not installed${NC}" >&2
    exit 2
fi

# 收集所有待处理 JSON 文件
FILES=()
for t in "${TARGETS[@]}"; do
    if [ -d "$t" ]; then
        while IFS= read -r f; do FILES+=("$f"); done < <(find "$t" -maxdepth 1 -name '*.json' -type f | sort)
    elif [ -f "$t" ]; then
        FILES+=("$t")
    else
        echo -e "${RED}Error: $t does not exist${NC}" >&2
        exit 2
    fi
done

if [ ${#FILES[@]} -eq 0 ]; then
    echo -e "${YELLOW}No JSON files found${NC}"
    exit 0
fi

TOTAL=0
CHANGED=0
SKIPPED=0
FAILED=0

normalize_one() {
    local file="$1"
    local before after
    before=$(cat "$file")

    # 用 jq 完成全部改写
    if ! after=$(echo "$before" | jq \
        --arg prom "$PROM_UID" \
        --arg loki "$LOKI_UID" \
        --arg tempo "$TEMPO_UID" \
        --arg am "$AM_UID" \
        --arg ch "$CH_UID" \
        '
        # 1) 删除外层 __inputs / __requires
        del(.__inputs, .__requires)

        # 2) 递归把所有 datasource 对象里的 uid（形如 ${xxx}）按 type 替换为固定 uid
        | walk(
            if type == "object" and has("type") and has("uid")
               and (.uid | type) == "string"
               and (.uid | test("^\\$\\{.+\\}$"))
            then
              if .type == "prometheus"   then .uid = $prom
              elif .type == "loki"       then .uid = $loki
              elif .type == "tempo"      then .uid = $tempo
              elif .type == "alertmanager" then .uid = $am
              elif .type == "grafana-clickhouse-datasource" then .uid = $ch
              else .  # 未知类型保持不动，由人工处理
              end
            else .
            end
          )

        # 3) 处理简写形式：datasource: "${xxx}"（旧版 schema）
        | walk(
            if type == "object" and has("datasource")
               and (.datasource | type) == "string"
               and (.datasource | test("^\\$\\{.+\\}$"))
            then .datasource = $prom
            else .
            end
          )

        # 4) 删除 templating.list 中 type=datasource 的变量
        | if .templating? and .templating.list?
          then .templating.list |= map(select(.type != "datasource"))
          else .
          end
        '); then
        echo -e "  ${RED}❌ $file: jq processing failed${NC}"
        FAILED=$((FAILED + 1))
        return
    fi

    # 计算变更摘要
    local diff_lines
    diff_lines=$(diff <(echo "$before") <(echo "$after") | grep -c '^[<>]' || true)

    if [ "$diff_lines" = "0" ]; then
        echo -e "  ${BLUE}— $file: already normalized, skip${NC}"
        SKIPPED=$((SKIPPED + 1))
        return
    fi

    # 报告改写明细
    local has_inputs has_requires var_count tpl_dropped uid_replaced
    has_inputs=$(echo "$before"   | jq 'has("__inputs")')
    has_requires=$(echo "$before" | jq 'has("__requires")')
    tpl_dropped=$(echo "$before"  | jq '[.templating.list[]? | select(.type=="datasource")] | length')
    uid_replaced=$(echo "$before" | jq -r '[.. | objects | select(has("type") and has("uid")) | select(.uid | type=="string") | select(.uid | test("^\\$\\{.+\\}$"))] | length')

    echo -e "  ${GREEN}✓ $file${NC}"
    echo -e "      __inputs removed:        $has_inputs"
    echo -e "      __requires removed:      $has_requires"
    echo -e "      datasource vars dropped: $tpl_dropped"
    echo -e "      uid placeholders rewritten: $uid_replaced"

    if [ "$CHECK_ONLY" = "true" ]; then
        CHANGED=$((CHANGED + 1))
        return
    fi

    # 写回前格式化为带 2 空格缩进 + 行尾换行
    echo "$after" | jq --indent 2 '.' > "$file.tmp" && mv "$file.tmp" "$file"
    CHANGED=$((CHANGED + 1))
}

echo "=== Dashboard Normalizer ==="
echo "  prometheus uid : $PROM_UID"
echo "  loki uid       : $LOKI_UID"
echo "  tempo uid      : $TEMPO_UID"
echo "  mode           : $([ "$CHECK_ONLY" = "true" ] && echo 'check (read-only)' || echo 'rewrite')"
echo "  files          : ${#FILES[@]}"
echo ""

for f in "${FILES[@]}"; do
    TOTAL=$((TOTAL + 1))
    normalize_one "$f"
done

echo ""
echo "========================================="
echo -e "  total: $TOTAL  ${GREEN}changed: $CHANGED${NC}  ${BLUE}skipped: $SKIPPED${NC}  ${RED}failed: $FAILED${NC}"
echo "========================================="

if [ "$FAILED" -gt 0 ]; then
    exit 1
fi

if [ "$CHECK_ONLY" = "true" ] && [ "$CHANGED" -gt 0 ]; then
    echo -e "${YELLOW}Some dashboards need normalization. Run without --check to fix.${NC}"
    exit 1
fi

exit 0
