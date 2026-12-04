#!/usr/bin/env python3
"""
DOCP 告警规则对比预览工具

解析 values.yaml，模拟 Helm 模板渲染逻辑，输出"客户环境 vs 家里环境"的告警对比报告。
支持 env_scope、test_override、alert_overrides 三层覆盖机制。

用法：
    python3 preview_alert_rules.py [--values PATH] [--format table|json|markdown] [--filter KEYWORD]

示例：
    # 默认输出表格
    python3 preview_alert_rules.py

    # 只看 Nginx 相关
    python3 preview_alert_rules.py --filter nginx

    # 输出 Markdown（可粘贴到文档）
    python3 preview_alert_rules.py --format markdown

    # 指定 values 路径
    python3 preview_alert_rules.py --values /path/to/values.yaml
"""

import argparse
import json
import os
import re
import sys

try:
    import yaml
except ImportError:
    print("ERROR: 需要 pyyaml 库。请执行: pip3 install pyyaml", file=sys.stderr)
    sys.exit(1)


# ============================================================
# 常量
# ============================================================

SEVERITY_ORDER = {"critical": 0, "warning": 1, "info": 2, "none": 3}

# severity 直接决定推送级别
PUSH_LEVEL_MAP = {
    "critical": ("P0", "实时推送（企微+邮件）"),
    "warning": ("P1", "实时推送（企微）"),
    "info": ("P2", "每天汇总 1 次"),
    "none": ("P3", "仅落盘（不推送）"),
}


def get_push_level(severity):
    """根据 severity 推算推送级别"""
    if severity in PUSH_LEVEL_MAP:
        return PUSH_LEVEL_MAP[severity]
    return ("?", f"severity={severity}")


def is_home_environment(product_domain, alert_environment="auto"):
    """判断是否是家里环境

    优先级：alert_environment 强覆盖 > 域名后缀自动判断
    - "auto"     按域名后缀（*.woa.com → 家里）
    - "home"     强制家里环境
    - "customer" 强制客户环境
    """
    if alert_environment == "home":
        return True
    if alert_environment == "customer":
        return False
    return product_domain.endswith("woa.com")


# ============================================================
# 解析逻辑
# ============================================================

def parse_rules(values_data):
    """
    解析 values.yaml 中的告警规则，模拟 Helm 渲染逻辑。

    返回: [
        {
            "alert": str,
            "group": str,
            "tier": str,
            "customer": {
                "expr": str, "for": str, "severity": str,
                "push_level": str, "push_desc": str,
            } | None,
            "home": { ... } | None,
            "diff_type": "same" | "override" | "customer_only"
                       | "home_only" | "disabled_home" | "disabled_customer",
            "diff_fields": [str],  # 哪些字段有差异
        }
    ]
    """
    alert_config = values_data.get("grafana", {}).get("alert", {})
    rule_groups = alert_config.get("rules", [])
    alert_overrides = alert_config.get("alert_overrides", {}) or {}
    product_domain = values_data.get("tad", {}).get("global", {}).get(
        "product_domain", ""
    )

    results = []

    for group in rule_groups:
        group_name = group.get("name", "unknown")
        group_labels = group.get("labels", {})
        group_tier = group_labels.get("tier", "")
        group_env_scope = group.get("env_scope", "all")

        # 组级 env_scope 过滤
        customer_group_skip = (group_env_scope == "test_only")
        home_group_skip = (group_env_scope == "customer_only")

        for rule in group.get("rules", []):
            alert_name = rule.get("alert", "unknown")
            rule_env_scope = rule.get("env_scope", "all")
            base_expr = rule.get("expr", "")
            base_for = rule.get("for", "0s")
            base_severity = rule.get("labels", {}).get("severity", "none")

            # 规则级 env_scope 过滤
            customer_skip = customer_group_skip or (rule_env_scope == "test_only")
            home_skip = home_group_skip or (rule_env_scope == "customer_only")

            # alert_overrides 的 enabled 开关
            co = alert_overrides.get(alert_name, {}) or {}
            if co.get("enabled") is False:
                customer_skip = True
                home_skip = True

            # --- 客户环境渲染 ---
            customer_info = None
            if not customer_skip:
                c_expr = co.get("expr", base_expr)
                c_for = co.get("for", base_for)
                c_severity = co.get("severity", base_severity)
                c_push = get_push_level(c_severity)
                c_expr_display = c_expr.replace("__PRODUCT_DOMAIN__", f"{product_domain}")
                customer_info = {
                    "expr": c_expr_display,
                    "for": c_for,
                    "severity": c_severity,
                    "push_level": c_push[0],
                    "push_desc": c_push[1],
                }

            # --- 家里环境渲染 ---
            home_info = None
            if not home_skip:
                h_expr = base_expr
                h_for = base_for
                h_severity = base_severity

                # Step 1: test_override
                to = rule.get("test_override", {}) or {}
                if to:
                    if "expr" in to:
                        h_expr = to["expr"]
                    if "for" in to:
                        h_for = to["for"]
                    to_labels = to.get("labels", {}) or {}
                    if "severity" in to_labels:
                        h_severity = to_labels["severity"]

                # Step 2: alert_overrides（同样作用于家里环境）
                if co.get("expr"):
                    h_expr = co["expr"]
                if co.get("for"):
                    h_for = co["for"]
                if co.get("severity"):
                    h_severity = co["severity"]

                h_push = get_push_level(h_severity)
                h_expr_display = h_expr.replace("__PRODUCT_DOMAIN__", f"{product_domain}")
                home_info = {
                    "expr": h_expr_display,
                    "for": h_for,
                    "severity": h_severity,
                    "push_level": h_push[0],
                    "push_desc": h_push[1],
                }

            # --- 计算差异 ---
            diff_type = "same"
            diff_fields = []

            if customer_info is None and home_info is None:
                diff_type = "disabled"
            elif customer_info is None:
                diff_type = "home_only"
            elif home_info is None:
                diff_type = "customer_only"
            else:
                for field in ["severity", "push_level", "for"]:
                    if customer_info[field] != home_info[field]:
                        diff_fields.append(field)
                # expr 对比（简化：只比较阈值/upstream 是否变化）
                if customer_info["expr"] != home_info["expr"]:
                    diff_fields.append("expr")
                if diff_fields:
                    diff_type = "override"

            results.append({
                "alert": alert_name,
                "group": group_name,
                "tier": group_tier,
                "customer": customer_info,
                "home": home_info,
                "diff_type": diff_type,
                "diff_fields": diff_fields,
            })

    return results


# ============================================================
# 输出格式化
# ============================================================

def format_table(results, filter_keyword=None):
    """输出终端表格"""
    if filter_keyword:
        results = [r for r in results if filter_keyword.lower() in r["alert"].lower()
                   or filter_keyword.lower() in r["group"].lower()
                   or filter_keyword.lower() in r["tier"].lower()]

    # 分类
    customer_only = [r for r in results if r["diff_type"] == "customer_only"]
    home_only = [r for r in results if r["diff_type"] == "home_only"]
    overrides = [r for r in results if r["diff_type"] == "override"]
    same = [r for r in results if r["diff_type"] == "same"]
    disabled = [r for r in results if r["diff_type"] == "disabled"]

    total = len(results)
    lines = []
    sep = "=" * 80

    lines.append(sep)
    lines.append(f"  告警规则对比报告  |  共 {total} 条规则")
    lines.append(
        f"  差异 {len(overrides)} 条 | 仅客户 {len(customer_only)} 条"
        f" | 仅家里 {len(home_only)} 条 | 相同 {len(same)} 条"
        f" | 禁用 {len(disabled)} 条"
    )
    lines.append(sep)

    if customer_only:
        lines.append("")
        lines.append(f"  [仅客户环境] ({len(customer_only)} 条)")
        lines.append("  " + "-" * 60)
        for r in customer_only:
            c = r["customer"]
            lines.append(f"    {r['alert']:<45} [{c['severity']}] {c['push_level']}")

    if home_only:
        lines.append("")
        lines.append(f"  [仅家里环境] ({len(home_only)} 条)")
        lines.append("  " + "-" * 60)
        for r in home_only:
            h = r["home"]
            lines.append(f"    {r['alert']:<45} [{h['severity']}] {h['push_level']}")

    if overrides:
        lines.append("")
        lines.append(f"  [有差异] ({len(overrides)} 条)")
        lines.append("  " + "-" * 60)
        # 表头
        lines.append(f"  {'告警名':<35} {'客户环境':<25} {'家里环境':<25} {'差异字段'}")
        lines.append("  " + "-" * 100)
        for r in overrides:
            c = r["customer"]
            h = r["home"]
            c_desc = f"{c['severity']} {c['push_level']} for={c['for']}"
            h_desc = f"{h['severity']} {h['push_level']} for={h['for']}"
            diff_str = ",".join(r["diff_fields"])
            lines.append(f"  {r['alert']:<35} {c_desc:<25} {h_desc:<25} {diff_str}")
            # 如果 expr 有差异，显示简化对比
            if "expr" in r["diff_fields"]:
                c_short = _shorten_expr(c["expr"])
                h_short = _shorten_expr(h["expr"])
                if c_short != h_short:
                    lines.append(f"    客户 expr: {c_short}")
                    lines.append(f"    家里 expr: {h_short}")

    if same:
        lines.append("")
        lines.append(f"  [两环境相同] ({len(same)} 条)")
        lines.append("  " + "-" * 60)
        for r in same:
            c = r["customer"]
            lines.append(f"    {r['alert']:<45} [{c['severity']}] {c['push_level']}")

    if disabled:
        lines.append("")
        lines.append(f"  [已禁用] ({len(disabled)} 条)")
        lines.append("  " + "-" * 60)
        for r in disabled:
            lines.append(f"    {r['alert']}")

    lines.append("")
    lines.append(sep)

    return "\n".join(lines)


def format_markdown(results, filter_keyword=None):
    """输出 Markdown 格式"""
    if filter_keyword:
        results = [r for r in results if filter_keyword.lower() in r["alert"].lower()
                   or filter_keyword.lower() in r["group"].lower()
                   or filter_keyword.lower() in r["tier"].lower()]

    customer_only = [r for r in results if r["diff_type"] == "customer_only"]
    home_only = [r for r in results if r["diff_type"] == "home_only"]
    overrides = [r for r in results if r["diff_type"] == "override"]
    same = [r for r in results if r["diff_type"] == "same"]
    disabled = [r for r in results if r["diff_type"] == "disabled"]

    lines = []
    lines.append("# 告警规则对比报告")
    lines.append("")
    lines.append(
        f"> 共 **{len(results)}** 条规则"
        f" | 差异 **{len(overrides)}**"
        f" | 仅客户 **{len(customer_only)}**"
        f" | 仅家里 **{len(home_only)}**"
        f" | 相同 **{len(same)}**"
        f" | 禁用 **{len(disabled)}**"
    )
    lines.append("")

    if overrides:
        lines.append("## 有差异的规则")
        lines.append("")
        lines.append("| 告警名 | 客户环境 | 家里环境 | 差异字段 |")
        lines.append("|---|---|---|---|")
        for r in overrides:
            c = r["customer"]
            h = r["home"]
            c_desc = f"`{c['severity']}` {c['push_level']} for={c['for']}"
            h_desc = f"`{h['severity']}` {h['push_level']} for={h['for']}"
            diff_str = ", ".join(r["diff_fields"])
            lines.append(f"| {r['alert']} | {c_desc} | {h_desc} | {diff_str} |")
        lines.append("")

    if customer_only:
        lines.append("## 仅客户环境")
        lines.append("")
        lines.append("| 告警名 | severity | 推送级别 |")
        lines.append("|---|---|---|")
        for r in customer_only:
            c = r["customer"]
            lines.append(f"| {r['alert']} | `{c['severity']}` | {c['push_level']} |")
        lines.append("")

    if home_only:
        lines.append("## 仅家里环境")
        lines.append("")
        lines.append("| 告警名 | severity | 推送级别 |")
        lines.append("|---|---|---|")
        for r in home_only:
            h = r["home"]
            lines.append(f"| {r['alert']} | `{h['severity']}` | {h['push_level']} |")
        lines.append("")

    if same:
        lines.append("## 两环境相同")
        lines.append("")
        lines.append("| 告警名 | severity | 推送级别 | for |")
        lines.append("|---|---|---|---|")
        for r in same:
            c = r["customer"]
            lines.append(f"| {r['alert']} | `{c['severity']}` | {c['push_level']} | {c['for']} |")
        lines.append("")

    return "\n".join(lines)


def format_json(results, filter_keyword=None):
    """输出 JSON 格式"""
    if filter_keyword:
        results = [r for r in results if filter_keyword.lower() in r["alert"].lower()
                   or filter_keyword.lower() in r["group"].lower()
                   or filter_keyword.lower() in r["tier"].lower()]
    return json.dumps(results, ensure_ascii=False, indent=2)


def _shorten_expr(expr, max_len=80):
    """缩短 expr 用于展示"""
    expr = expr.strip()
    if len(expr) <= max_len:
        return expr
    # 提取 upstream 过滤条件
    m = re.search(r'upstream[=~]+"([^"]+)"', expr)
    if m:
        return f"...upstream=~\"{m.group(1)}\"..."
    # 提取阈值
    m = re.search(r'[><=]+\s*[\d.]+', expr)
    if m:
        return f"...{m.group(0).strip()}"
    return expr[:max_len] + "..."


# ============================================================
# CLI
# ============================================================

def find_values_yaml():
    """自动寻找 values.yaml"""
    script_dir = os.path.dirname(os.path.abspath(__file__))
    candidates = [
        os.path.join(script_dir, "..", "values.yaml"),
        os.path.join(script_dir, "..", "..", "..", "..", ".tad", "applications", "otel-other", "values.yaml"),
    ]
    for c in candidates:
        p = os.path.normpath(c)
        if os.path.isfile(p):
            return p
    return None


def main():
    parser = argparse.ArgumentParser(
        description="DOCP 告警规则对比预览工具 — 输出客户/家里环境的告警差异",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
示例:
  python3 preview_alert_rules.py                       # 默认表格输出
  python3 preview_alert_rules.py --filter nginx        # 只看 Nginx 相关
  python3 preview_alert_rules.py --format markdown     # Markdown 输出
  python3 preview_alert_rules.py --format json         # JSON 输出
        """
    )
    parser.add_argument("--values", "-v", help="values.yaml 路径（默认自动查找）")
    parser.add_argument("--format", "-f", choices=["table", "json", "markdown", "md"],
                        default="table", help="输出格式（默认 table）")
    parser.add_argument("--filter", help="按关键词过滤告警名/组名/tier")

    args = parser.parse_args()

    # 查找 values.yaml
    values_path = args.values
    if not values_path:
        values_path = find_values_yaml()
    if not values_path or not os.path.isfile(values_path):
        print(f"ERROR: 找不到 values.yaml，请用 --values 指定路径", file=sys.stderr)
        sys.exit(1)

    print(f"读取: {os.path.abspath(values_path)}", file=sys.stderr)

    with open(values_path, "r", encoding="utf-8") as f:
        data = yaml.safe_load(f)

    # 输出当前环境判断信息
    alert_config = data.get("grafana", {}).get("alert", {})
    alert_env = alert_config.get("alert_environment", "auto") or "auto"
    product_domain = data.get("tad", {}).get("global", {}).get(
        "product_domain", ""
    )
    actual_home = is_home_environment(product_domain, alert_env)
    env_label = "家里环境" if actual_home else "客户环境"
    print(
        f"环境: domain={product_domain}, "
        f"alert_environment={alert_env}, "
        f"判定={env_label}",
        file=sys.stderr
    )

    results = parse_rules(data)

    fmt = args.format
    if fmt in ("markdown", "md"):
        output = format_markdown(results, args.filter)
    elif fmt == "json":
        output = format_json(results, args.filter)
    else:
        output = format_table(results, args.filter)

    print(output)


if __name__ == "__main__":
    main()
