# adp-data-cleanup

MySQL 过期数据与 ES 日期索引的定时清理（CronJob），迁移自私有化 tad.adp 应用
`.tad/applications/adp-data-cleanup`（appVersion 2.0.0）。

## 功能

- **job / task 两层模型**：`cleanup.jobs` 每项渲染一个独立 CronJob；`cleanup.tasks` 每项是一个清理任务，
  通过 `job` 字段归属到某个 CronJob。任务默认值（`cleanup.defaults`）可在任务上逐项覆盖。
- **清理类型**（镜像内 `script/cleanup/handlers/`，按 `type` 注册）：
  - `mysql_by_time`：按时间列索引批量删除（`SELECT id WHERE time < 阈值 LIMIT n` → `DELETE IN`）
  - `mysql_by_id`：主键 keyset 分页扫描、程序内比对时间后小批删除（适配无时间索引的大表）
  - `es_index`：按索引名白名单正则 + 尾部日期（UTC）删除过期 ES 索引
- **执行记录**：每次执行写入 `db_data_cleanup_adp` 的 `t_cleanup_run` / `t_cleanup_run_task`
  （含心跳、尝试次数、日志尾部），供 private-op「运维管理 / 数据清理」页面展示、手动触发与取消。
  记录库自身也由任务 `cleanup_run` / `cleanup_run_task` 清理（默认保留 90 天）。
- **保护机制**：MySQL 命名锁防同任务并发；批间限速；单任务超时退出（剩余下次继续）；
  `concurrencyPolicy: Forbid` 防 CronJob 并发。

## 默认任务

| 任务 | 目标 | 保留 | 说明 |
|------|------|------|------|
| `pipeline_detail` | `db_llm_robot_history_prod.t_pipeline_detail` | 7 天 | `mysql_by_id`，大表按主键扫 |
| `chat_prompt` | `db_llm_robot.t_chat_prompt` | 7 天 | `mysql_by_time` |
| `check_task` | `db_llm_robot.t_check_task` | 1 天 | 单次限 40 分钟，积压分次清 |
| `cleanup_run` / `cleanup_run_task` | `db_data_cleanup_adp.*` | 90 天 | 清理记录自身 |
| `gateway_logs` | ES `gateway-logs-*` 索引 | 15 天 | 迁移自 lke-ti-gateway gateway-logs-cleanup |
| `kube_events` | ES `kube-events-prod-*` 索引 | 15 天 | 同上 |

调度：`daily` 每天 UTC 19:00（北京时间 03:00）；`es` 每天 UTC 02:15。

## 专有云适配（与私有化的差异）

1. **命名空间**：跟随 `.Release.Namespace`（adp umbrella 单 release），不再用 `tad.namespace`。
2. **凭据**：MySQL / ES 连接信息统一从 `infra-credentials` Secret（`INFRA_MIDDLEWARES_DB_0_*` /
   `INFRA_MIDDLEWARES_ES_0_*`）注入，兼容 native / vault 两种 `global.secrets.provider`；
   不再在 values 明文引用 `tad.global.db` / `tad.global.es`。
3. **建库建表**：`sql/` 目录经 ConfigMap 挂载，由 pre-install/pre-upgrade 钩子 Job 用清理镜像内的
   python3 + pymysql 执行（幂等 `IF NOT EXISTS`），不再依赖 `adp-job-toolbox` 镜像与 chart tgz 包下载。
4. **调度**：去掉私有化专属节点亲和（`infra.tce.io/material`），默认容忍全部污点
   （`tolerateAllTaints`，对齐 log-cleaner），单节点 / master 污点集群也能跑。
5. **vault 模式**：钩子 Job 与 CronJob Pod 均注入 `waitInfraCredentials` initContainer 等待 ESO 同步，
   配套最小权限 SA/Role（仅 get `infra-credentials`）。

## 与 private-op 的契约（不可破坏）

- CronJob / Job / Pod 带标签 `adp-data-cleanup/job=<job名>`，op 按此标签查找。
- 容器名固定 `data-cleanup`；op 手动触发以 `jobTemplate` 为模板创建 Job，覆盖 env
  `TASK_IDS` / `TRIGGER` / `OPERATOR`。
- 任务清单 ConfigMap 挂在名为 `tasks` 的 volume 上，op 由此找到 ConfigMap 名读取任务列表。
- `RUN_ID` 经 downward API 取 Pod 标签 `job-name`（= k8s Job 名），写入 `t_cleanup_run.f_run_id`。

## 镜像

镜像内容为 `script/`（入口 `main.py` + `cleanup` 包 + `requirements.txt` 的 pymysql），
构建定义在源仓 `.tad/build/adp-data-cleanup/Dockerfile.*`。`.image` 文件中的 tag 为占位，
**镜像构建并转仓到目标 registry 后需更新 tag**（构建期 `replace-images.sh` 会按 `.image` 重写 values）。

## 手工触发

推荐用 op「运维管理 / 数据清理」页面（可触发整个 job 或单个任务、取消执行、看日志）。
命令行等价方式：

```bash
kubectl create job --from=cronjob/adp-data-cleanup cleanup-manual-$(date +%s) -n <namespace>
kubectl logs -f job/cleanup-manual-<ts> -n <namespace>
```

## 新增任务

只改 `values.yaml` 的 `cleanup.tasks`（新增 CronJob 时间档则加 `cleanup.jobs`），升级后新 Pod 自动生效；
新增清理类型需在镜像内 `script/cleanup/handlers/` 加 handler 并注册 `type`。
