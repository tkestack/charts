#!/bin/bash
# ============================================================
# 告警规则本地验证脚本
# 验证链路：values.yaml → Helm 模板 → Prometheus 规则 → Alertmanager 路由
#
# 用法：
#   ./scripts/validate_alert_rules.sh                # 验证全部
#   ./scripts/validate_alert_rules.sh --env test     # 仅验证 test 环境
#   ./scripts/validate_alert_rules.sh --env customer # 仅验证客户环境
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CHART_DIR="$(dirname "$SCRIPT_DIR")"
TMP_DIR="/tmp/alert-rule-validate-$$"
mkdir -p "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'

PASS=0
FAIL=0
WARN=0

pass() { echo -e "  ${GREEN}✅ $1${NC}"; PASS=$((PASS + 1)); }
fail() { echo -e "  ${RED}❌ $1${NC}"; FAIL=$((FAIL + 1)); }
warn() { echo -e "  ${YELLOW}⚠️  $1${NC}"; WARN=$((WARN + 1)); }

ENV_FILTER="${2:-all}"

# ============================================================
# 第 1 层：YAML 语法检查
# ============================================================
echo ""
echo "=== 第 1 层：YAML 语法检查 ==="

if python3 -c "import yaml; yaml.safe_load(open('$CHART_DIR/values.yaml'))" 2>/dev/null; then
    pass "values.yaml YAML 语法合法"
else
    fail "values.yaml YAML 语法错误"
fi

# ============================================================
# 第 2 层：规则字段完整性检查
# ============================================================
echo ""
echo "=== 第 2 层：规则字段完整性检查 ==="

python3 << PYEOF
import yaml, sys

with open("$CHART_DIR/values.yaml") as f:
    values = yaml.safe_load(f)

rules = values.get("grafana", {}).get("alert", {}).get("rules", [])
errors = []
warnings = []
stats = {"total_groups": 0, "total_rules": 0, "env_scope": {}, "test_override": 0, "severity": {}, "priority": {}}

valid_env_scopes = {"all", "customer_only", "test_only"}
valid_severities = {"critical", "warning", "info"}

for group in rules:
    stats["total_groups"] += 1
    group_name = group.get("name", "unnamed")
    group_scope = group.get("env_scope", "all")

    if group_scope not in valid_env_scopes:
        errors.append(f"[{group_name}] 无效 env_scope: {group_scope}")

    stats["env_scope"][group_scope] = stats["env_scope"].get(group_scope, 0) + 1

    for rule in group.get("rules", []):
        stats["total_rules"] += 1
        alert = rule.get("alert", "unnamed")

        # 必填字段检查
        if not rule.get("expr"):
            errors.append(f"[{group_name}/{alert}] 缺少 expr")
        if not rule.get("for") and rule.get("for") != "0s":
            warnings.append(f"[{group_name}/{alert}] 缺少 for 字段")

        # labels 检查
        labels = rule.get("labels", {})
        severity = labels.get("severity")
        if not severity:
            errors.append(f"[{group_name}/{alert}] 缺少 severity")
        elif severity not in valid_severities:
            errors.append(f"[{group_name}/{alert}] 无效 severity: {severity}")
        stats["severity"][severity] = stats["severity"].get(severity, 0) + 1

        priority = labels.get("priority", "")
        if priority:
            stats["priority"][priority] = stats["priority"].get(priority, 0) + 1

        # annotations 检查
        annotations = rule.get("annotations", {})
        if not annotations.get("summary"):
            warnings.append(f"[{group_name}/{alert}] 缺少 annotations.summary")

        # env_scope 检查（规则级）
        rule_scope = rule.get("env_scope", "all")
        if rule_scope not in valid_env_scopes:
            errors.append(f"[{group_name}/{alert}] 无效 env_scope: {rule_scope}")

        # test_override 检查
        override = rule.get("test_override")
        if override:
            stats["test_override"] += 1
            if not isinstance(override, dict):
                errors.append(f"[{group_name}/{alert}] test_override 必须是 dict")
            else:
                for key in override:
                    if key not in ("expr", "for", "labels"):
                        warnings.append(f"[{group_name}/{alert}] test_override 未知字段: {key}")

# 输出
print(f"  规则组: {stats['total_groups']}, 规则数: {stats['total_rules']}")
print(f"  severity 分布: {stats['severity']}")
print(f"  priority 分布: {stats['priority']}")
print(f"  env_scope 分布: {stats['env_scope']}")
print(f"  test_override 数量: {stats['test_override']}")

if errors:
    print(f"\n  ❌ 错误 ({len(errors)}):")
    for e in errors:
        print(f"    - {e}")
    sys.exit(1)

if warnings:
    print(f"\n  ⚠️  警告 ({len(warnings)}):")
    for w in warnings:
        print(f"    - {w}")

if not errors:
    print(f"\n  ✅ 字段完整性检查通过")
PYEOF
if [ $? -eq 0 ]; then
    PASS=$((PASS + 1))
else
    FAIL=$((FAIL + 1))
fi

# ============================================================
# 第 3 层：Helm 模板渲染验证
# ============================================================
echo ""
echo "=== 第 3 层：Helm 模板渲染验证 ==="

# test 环境渲染
if [ "$ENV_FILTER" = "all" ] || [ "$ENV_FILTER" = "test" ]; then
    echo "  --- test 环境 (test.docs.woa.com) ---"
    if helm template otel-other "$CHART_DIR" \
        --set tad.global.product_domain=test.docs.woa.com \
        --set tad.global.product_schema=https \
        --set tad.global.tls.enable=false \
        --set tad.global.cos.type=minio \
        --set tad.global.cos.host=minio \
        --set tad.global.opentelemetry.httpaddr=localhost:4318 \
        --set tad.global.env_name=test \
        > "$TMP_DIR/rendered-test.yaml" 2>"$TMP_DIR/helm-test-err.txt"; then
        pass "test 环境 Helm 模板渲染成功"

        # 提取 alert_rule.yaml 内容
        python3 -c "
import yaml, sys
docs = list(yaml.safe_load_all(open('$TMP_DIR/rendered-test.yaml')))
for doc in docs:
    if doc and doc.get('kind') == 'ConfigMap':
        data = doc.get('data', {})
        if 'alert_rule.yaml' in data:
            print(data['alert_rule.yaml'])
            sys.exit(0)
print('alert_rule.yaml not found in any ConfigMap')
sys.exit(1)
" > "$TMP_DIR/alert-rules-test.yaml" 2>/dev/null

        if [ -s "$TMP_DIR/alert-rules-test.yaml" ]; then
            # 统计 test 环境生成的规则数
            test_rule_count=$(grep -c '^\s*- alert:' "$TMP_DIR/alert-rules-test.yaml" 2>/dev/null || echo "0")
            pass "test 环境生成 $test_rule_count 条告警规则"

            # 检查不应出现的规则
            if grep -q 'PolarisPodCreated' "$TMP_DIR/alert-rules-test.yaml" 2>/dev/null; then
                fail "test 环境不应包含 PolarisPodCreated (env_scope=customer_only)"
            else
                pass "test 环境正确排除了 customer_only 规则"
            fi

            # 检查 test_override 是否生效
            if grep -q 'container_cpu_usage_percentage > 95' "$TMP_DIR/alert-rules-test.yaml" 2>/dev/null; then
                pass "test_override 生效：PodCPUUsage 阈值已放宽到 95%"
            elif grep -q 'container_cpu_usage_percentage > 80' "$TMP_DIR/alert-rules-test.yaml" 2>/dev/null; then
                fail "test_override 未生效：PodCPUUsage 仍为 80%"
            fi
        else
            warn "未能从渲染结果中提取 alert_rule.yaml"
        fi
    else
        fail "test 环境 Helm 模板渲染失败"
        cat "$TMP_DIR/helm-test-err.txt" | head -10
    fi
fi

# 客户环境渲染
if [ "$ENV_FILTER" = "all" ] || [ "$ENV_FILTER" = "customer" ]; then
    echo "  --- 客户环境 (customer.example.com) ---"
    if helm template otel-other "$CHART_DIR" \
        --set tad.global.product_domain=customer.example.com \
        --set tad.global.product_schema=https \
        --set tad.global.tls.enable=false \
        --set tad.global.cos.type=minio \
        --set tad.global.cos.host=minio \
        --set tad.global.opentelemetry.httpaddr=localhost:4318 \
        --set tad.global.env_name=prod \
        > "$TMP_DIR/rendered-customer.yaml" 2>"$TMP_DIR/helm-customer-err.txt"; then
        pass "客户环境 Helm 模板渲染成功"

        python3 -c "
import yaml, sys
docs = list(yaml.safe_load_all(open('$TMP_DIR/rendered-customer.yaml')))
for doc in docs:
    if doc and doc.get('kind') == 'ConfigMap':
        data = doc.get('data', {})
        if 'alert_rule.yaml' in data:
            print(data['alert_rule.yaml'])
            sys.exit(0)
print('alert_rule.yaml not found')
sys.exit(1)
" > "$TMP_DIR/alert-rules-customer.yaml" 2>/dev/null

        if [ -s "$TMP_DIR/alert-rules-customer.yaml" ]; then
            customer_rule_count=$(grep -c '^\s*- alert:' "$TMP_DIR/alert-rules-customer.yaml" 2>/dev/null || echo "0")
            pass "客户环境生成 $customer_rule_count 条告警规则"

            # 检查不应出现的规则
            if grep -q 'WaveAlert' "$TMP_DIR/alert-rules-customer.yaml" 2>/dev/null; then
                fail "客户环境不应包含 WaveAlert (env_scope=test_only)"
            else
                pass "客户环境正确排除了 test_only 规则"
            fi

            # 检查应使用原始阈值（不是 test_override 的）
            if grep -q 'container_cpu_usage_percentage > 80' "$TMP_DIR/alert-rules-customer.yaml" 2>/dev/null; then
                pass "客户环境使用原始阈值：PodCPUUsage > 80%"
            fi
        fi
    else
        fail "客户环境 Helm 模板渲染失败"
        cat "$TMP_DIR/helm-customer-err.txt" | head -10
    fi
fi

# ============================================================
# 第 4 层：Alertmanager 路由逻辑验证
# ============================================================
echo ""
echo "=== 第 4 层：Alertmanager 路由逻辑验证 ==="

python3 << PYEOF
import yaml, sys

with open("$CHART_DIR/values.yaml") as f:
    values = yaml.safe_load(f)

am = values.get("alertmanager", {})
route = am.get("route", {})
receivers = am.get("extra_receivers", [])

errors = []

# 检查 history receiver 存在
receiver_names = {r["name"] for r in receivers}
if "history" not in receiver_names:
    errors.append("缺少 history receiver")
else:
    print("  ✅ history receiver 存在")

# 检查 custom receiver 是否被禁用（注释掉）
if "custom" in receiver_names:
    url = None
    for r in receivers:
        if r["name"] == "custom":
            url = r.get("webhook_configs", [{}])[0].get("url", "")
    if "xxx" in str(url):
        errors.append("custom receiver 仍是占位符 URL")
    else:
        print("  ✅ custom receiver URL 已配置")
else:
    print("  ✅ custom receiver 已禁用（注释掉）")

# 检查第一条路由是 history
routes = route.get("routes", [])
if routes and routes[0].get("receiver") == "history" and routes[0].get("continue") == True:
    print("  ✅ 第一条路由是 history（全量落盘）且 continue=true")
else:
    errors.append("第一条路由应该是 history receiver 且 continue=true")

# 检查 group_by
group_by = route.get("group_by", [])
if "tier" in group_by and "namespace" in group_by:
    print(f"  ✅ group_by 包含 tier 和 namespace: {group_by}")
else:
    errors.append(f"group_by 建议包含 tier 和 namespace，当前: {group_by}")

# 检查 P2 日报路由
has_p2_daily = False
for r in routes:
    matchers = r.get("matchers", [])
    if any("priority" in m for m in matchers) and r.get("repeat_interval") == "24h":
        has_p2_daily = True
        break
if has_p2_daily:
    print("  ✅ P2 日报路由存在（priority=p1, repeat_interval=24h）")
else:
    errors.append("未找到 P2 日报路由")

if errors:
    for e in errors:
        print(f"  ❌ {e}")
    sys.exit(1)
else:
    print("  ✅ 路由逻辑验证通过")
PYEOF
if [ $? -eq 0 ]; then
    PASS=$((PASS + 1))
else
    FAIL=$((FAIL + 1))
fi

# ============================================================
# 总结
# ============================================================
echo ""
echo "========================================="
echo -e "  ${GREEN}通过: $PASS${NC}  ${RED}失败: $FAIL${NC}  ${YELLOW}警告: $WARN${NC}"
echo "========================================="

if [ $FAIL -gt 0 ]; then
    echo -e "${RED}验证未通过，请修复上述错误${NC}"
    exit 1
else
    echo -e "${GREEN}验证通过${NC}"
    exit 0
fi
