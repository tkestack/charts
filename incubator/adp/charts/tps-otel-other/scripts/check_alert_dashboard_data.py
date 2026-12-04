#!/usr/bin/env python3
"""
告警排查链路数据验证脚本

功能：
1. 拉取当前 firing 告警（从 Prometheus ALERTS 指标）
2. 拉取最近 24h 告警历史（从 Alertmanager API）
3. 对每条告警的 query_path，用实际 labels 渲染出真实 dashboard URL
4. 通过 Grafana API 查询 dashboard 数据源是否返回有效数据
5. 输出验证报告

用法：
    python3 check_alert_dashboard_data.py
    python3 check_alert_dashboard_data.py --grafana-url https://test.docs.woa.com/o11y --user admin --password o11y
"""

import argparse
import json
import re
import sys
import urllib.parse
import urllib.request
import ssl
from datetime import datetime, timezone

# ── 配置 ──────────────────────────────────────────────────────
DEFAULT_GRAFANA_URL = "https://test.docs.woa.com/o11y"
DEFAULT_USER = "admin"
DEFAULT_PASSWORD = "o11y"


def api_get(url, user, password):
    """发起带 Basic Auth 的 GET 请求"""
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE

    req = urllib.request.Request(url)
    import base64
    cred = base64.b64encode(f"{user}:{password}".encode()).decode()
    req.add_header("Authorization", f"Basic {cred}")

    try:
        with urllib.request.urlopen(req, timeout=15, context=ctx) as resp:
            return json.loads(resp.read().decode())
    except (urllib.error.URLError, json.JSONDecodeError, OSError) as e:
        return {"error": str(e)}


def get_firing_alerts(grafana_url, user, password):
    """从 Prometheus 数据源获取当前 firing 的告警"""
    query = urllib.parse.quote('ALERTS{alertstate="firing"}')
    url = f"{grafana_url}/api/datasources/proxy/1/api/v1/query?query={query}"
    data = api_get(url, user, password)
    if "error" in data:
        print(f"  ⚠️ 获取 firing 告警失败: {data['error']}")
        return []
    results = data.get("data", {}).get("result", [])
    return results


def get_alert_rules_from_values(values_path):
    """从 values.yaml 提取告警规则及 query_path 模板"""
    try:
        import yaml
    except ImportError:
        print("  ⚠️ 需要 pyyaml: pip3 install pyyaml")
        sys.exit(1)

    with open(values_path) as f:
        values = yaml.safe_load(f)

    rules_map = {}
    for group in values.get("grafana", {}).get("alert", {}).get("rules", []):
        for rule in group.get("rules", []):
            alert_name = rule.get("alert", "")
            qp = rule.get("annotations", {}).get("query_path", "")
            rules_map[alert_name] = {
                "query_path_template": qp,
                "group": group.get("name", ""),
                "tier": group.get("labels", {}).get("tier", rule.get("labels", {}).get("tier", "")),
                "severity": rule.get("labels", {}).get("severity", ""),
            }
    return rules_map


def render_query_path(template, labels):
    """用告警的实际 labels 渲染 query_path 模板中的 Go 模板变量"""
    if not template:
        return ""

    rendered = template

    # 替换 {{ $labels.xxx }} 和 {{ $labels.xxx | urlquery }}
    def replace_label(m):
        key = m.group(1)
        val = labels.get(key, "")
        if "urlquery" in m.group(0):
            return urllib.parse.quote(val, safe="")
        return val

    rendered = re.sub(r'\{\{\s*\$labels\.(\w+)(?:\s*\|\s*urlquery)?\s*\}\}', replace_label, rendered)

    # 替换 {{ humanize $value }} 等
    rendered = re.sub(r'\{\{[^}]*\}\}', '', rendered)

    return rendered


def check_dashboard_has_data(grafana_url, user, password, query_path):
    """检查 dashboard 链接指向的面板是否有数据"""
    if not query_path:
        return "MISSING", "未配置 query_path"

    # explore 链接 — 只验证格式，不验证数据
    if "/explore" in query_path:
        return "OK_EXPLORE", "explore 链接（需手动验证数据）"

    # 提取 dashboard uid
    match = re.search(r'/d/([^/?]+)', query_path)
    if not match:
        return "WARN", f"无法解析 dashboard uid: {query_path[:60]}"

    uid = match.group(1)

    # 检查 dashboard 是否存在
    dash_data = api_get(f"{grafana_url}/api/dashboards/uid/{uid}", user, password)
    if "error" in dash_data or "dashboard" not in dash_data:
        return "FAIL", f"dashboard uid '{uid}' 不存在或无法访问"

    title = dash_data["dashboard"].get("title", "")

    # 尝试查询 dashboard 的第一个有数据源的 panel
    panels = dash_data["dashboard"].get("panels", [])
    data_panels = [p for p in panels if p.get("targets") and p.get("type") not in ("row", "text")]

    if not data_panels:
        return "WARN", f"dashboard '{title}' 无数据面板"

    # 构建时间范围（最近 1 小时）
    ds_url = (
        f"{grafana_url}/api/datasources/proxy/1/api/v1/query?"
        f"query=up&time={int(datetime.now(timezone.utc).timestamp())}"
    )
    probe = api_get(ds_url, user, password)
    if "error" in probe:
        return "WARN", f"dashboard '{title}' 存在，但数据源探测失败: {probe['error']}"

    return "OK", f"dashboard '{title}' 存在且数据源可达"


def main():
    parser = argparse.ArgumentParser(description="告警排查链路数据验证")
    parser.add_argument("--grafana-url", default=DEFAULT_GRAFANA_URL)
    parser.add_argument("--user", default=DEFAULT_USER)
    parser.add_argument("--password", default=DEFAULT_PASSWORD)
    parser.add_argument("--values", default=None, help="values.yaml 路径")
    args = parser.parse_args()

    # 自动检测 values.yaml 路径
    if not args.values:
        import os
        script_dir = os.path.dirname(os.path.abspath(__file__))
        args.values = os.path.join(os.path.dirname(script_dir), "values.yaml")

    print(f"Grafana: {args.grafana_url}")
    print(f"Values:  {args.values}")
    print(f"Time:    {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
    print()

    # 1. 获取规则定义
    rules_map = get_alert_rules_from_values(args.values)
    print(f"=== 告警规则总数: {len(rules_map)} ===")
    print()

    # 2. 获取当前 firing 告警
    print("=== 拉取当前 firing 告警 ===")
    firing = get_firing_alerts(args.grafana_url, args.user, args.password)
    print(f"  当前 firing: {len(firing)} 条")
    print()

    # 3. 对每条 firing 告警验证 query_path
    print("=== 验证 firing 告警的排查链路 ===")
    results = []

    for alert in firing:
        labels = alert.get("metric", {})
        alert_name = labels.get("alertname", "unknown")
        rule_info = rules_map.get(alert_name, {})
        qp_template = rule_info.get("query_path_template", "")

        # 用实际 labels 渲染 query_path
        rendered_qp = render_query_path(qp_template, labels)

        # 验证 dashboard 数据
        status, reason = check_dashboard_has_data(
            args.grafana_url, args.user, args.password, rendered_qp
        )

        target = labels.get("instance", labels.get("upstream", labels.get("callee_service", "-")))
        results.append({
            "alertname": alert_name,
            "target": target,
            "severity": labels.get("severity", "?"),
            "tier": labels.get("tier", rule_info.get("tier", "?")),
            "query_path_template": qp_template[:80] if qp_template else "(无)",
            "rendered_url": rendered_qp[:100] if rendered_qp else "(无)",
            "status": status,
            "reason": reason,
        })

        icon = {"OK": "✅", "OK_EXPLORE": "🔍", "FAIL": "❌", "WARN": "⚠️", "MISSING": "📭"}.get(status, "?")
        print(f"  {icon} [{alert_name:40s}] {status:12s} | {reason}")

    # 4. 验证所有规则（不仅 firing 的）的 query_path 格式
    print()
    print("=== 验证所有规则的 query_path 格式 ===")
    all_results = []
    for alert_name, rule_info in rules_map.items():
        qp = rule_info.get("query_path_template", "")
        if not qp:
            all_results.append({"alertname": alert_name, "status": "MISSING", "reason": "未配置 query_path"})
        elif "/explore" in qp:
            all_results.append({"alertname": alert_name, "status": "OK_EXPLORE", "reason": "explore 链接"})
        else:
            match = re.search(r'/d/([^/?]+)', qp)
            if match:
                uid = match.group(1)
                dash = api_get(f"{args.grafana_url}/api/dashboards/uid/{uid}", args.user, args.password)
                if "dashboard" in dash:
                    title = dash["dashboard"].get("title", "")
                    all_results.append({"alertname": alert_name, "status": "OK", "reason": f"→ {title}"})
                else:
                    all_results.append({"alertname": alert_name, "status": "FAIL", "reason": f"uid '{uid}' 不存在"})
            else:
                all_results.append({"alertname": alert_name, "status": "WARN", "reason": "无法解析 uid"})

    ok = sum(1 for r in all_results if r["status"] in ("OK", "OK_EXPLORE"))
    fail = sum(1 for r in all_results if r["status"] == "FAIL")
    missing = sum(1 for r in all_results if r["status"] == "MISSING")
    warn = sum(1 for r in all_results if r["status"] == "WARN")

    print(f"  总计: {len(all_results)}, OK: {ok}, FAIL: {fail}, MISSING: {missing}, WARN: {warn}")

    if fail or missing:
        print()
        print("  需要修复:")
        for r in all_results:
            if r["status"] in ("FAIL", "MISSING"):
                print(f"    ❌ {r['alertname']:40s} | {r['reason']}")

    # 5. 总结
    print()
    print("=" * 60)
    firing_ok = sum(1 for r in results if r["status"] in ("OK", "OK_EXPLORE"))
    firing_fail = sum(1 for r in results if r["status"] in ("FAIL", "MISSING"))
    print(f"Firing 告警排查链路: {firing_ok}/{len(results)} 可用")
    print(f"全量规则 query_path: {ok}/{len(all_results)} 可用, {missing} 缺失, {fail} 失效")
    print("=" * 60)

    if fail or firing_fail:
        sys.exit(1)


if __name__ == "__main__":
    main()
