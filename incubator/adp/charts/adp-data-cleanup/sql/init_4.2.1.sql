-- ============================================================
-- adp-data-cleanup 运行记录库初始化 SQL
-- 库名:   db_data_cleanup_adp
-- 表:     t_cleanup_run       一次执行（一个 CronJob 触发 / op 手动触发的一个 k8s Job）一行
--         t_cleanup_run_task  一次执行里每个清理任务一行
--
-- 写入方: adp-data-cleanup 的清理脚本（CronJob / 手动触发的 Job）
-- 读取方: private-op（运维管理 / 数据清理：执行结果、手动触发）
--
-- 约定:
--   - f_run_id = 该次执行对应的 k8s Job 名（CronJob 创建的 Job 名带时间戳，手动触发由 op 指定），
--     Job 因 backoffLimit 重试时新 Pod 沿用同一个 f_run_id，由脚本按 f_run_id 覆盖更新并递增 f_attempt
--   - f_heartbeat_time 由脚本每个批次刷新；Job 被 OOM / activeDeadlineSeconds 杀死时来不及写终态，
--     读取方据此（状态仍是 RUNNING 且心跳长时间未更新）判定"异常终止"
--   - 本库的两张表自身也由 adp-data-cleanup 的任务清理（见 values.yaml 的 cleanup_run / cleanup_run_task）
--   - 全部语句幂等（IF NOT EXISTS），可重复执行
-- ============================================================
CREATE DATABASE IF NOT EXISTS `db_data_cleanup_adp` DEFAULT CHARSET utf8mb4 COLLATE utf8mb4_general_ci;
USE `db_data_cleanup_adp`;

CREATE TABLE IF NOT EXISTS `db_data_cleanup_adp`.`t_cleanup_run` (
  `f_id`             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '自增主键',
  `f_run_id`         VARCHAR(128)    CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL COMMENT '执行 ID，等于 k8s Job 名',
  `f_job_name`       VARCHAR(64)     CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL COMMENT 'values.yaml cleanup.jobs 的 key，如 daily / es',
  `f_cronjob_name`   VARCHAR(128)    CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT '' COMMENT '所属 CronJob 名',
  `f_trigger`        VARCHAR(16)     CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT 'SCHEDULE' COMMENT '触发方式：SCHEDULE 定时 / MANUAL 手动',
  `f_operator`       VARCHAR(64)     CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT '' COMMENT '手动触发的操作人，定时触发为空',
  `f_status`         VARCHAR(16)     CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT 'PENDING' COMMENT 'PENDING / RUNNING / SUCCESS / PARTIAL / FAILED / CANCELED',
  `f_task_ids`       VARCHAR(512)    CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT '' COMMENT '本次指定执行的任务 ID（逗号分隔），空表示该 job 下全部启用的任务',
  `f_pod_name`       VARCHAR(128)    CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT '' COMMENT '最近一次尝试的 Pod 名',
  `f_attempt`        INT UNSIGNED    NOT NULL DEFAULT 1 COMMENT '第几次尝试（Job 重试 Pod 时递增）',
  `f_deleted_total`  BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '本次执行删除/处理的总条数',
  `f_error_message`  TEXT            CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci COMMENT '整体失败原因（任务级错误见 t_cleanup_run_task）',
  `f_log_tail`       MEDIUMTEXT      CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci COMMENT '执行日志尾部（有长度上限），Pod 被回收后仍可查看',
  `f_start_time`     DATETIME        NULL DEFAULT NULL COMMENT '开始执行时间',
  `f_end_time`       DATETIME        NULL DEFAULT NULL COMMENT '结束时间，未结束为空',
  `f_heartbeat_time` DATETIME        NULL DEFAULT NULL COMMENT '最近心跳时间，用于识别异常终止',
  `f_create_time`    DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '记录创建时间',
  `f_update_time`    DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '记录更新时间',
  PRIMARY KEY (`f_id`),
  UNIQUE KEY `uk_run_id` (`f_run_id`),
  KEY `idx_job_time`    (`f_job_name`, `f_create_time`),
  KEY `idx_status_time` (`f_status`, `f_create_time`),
  KEY `idx_create_time` (`f_create_time`)
) ENGINE = InnoDB AUTO_INCREMENT = 1 DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_general_ci COMMENT = '数据清理执行记录表';

CREATE TABLE IF NOT EXISTS `db_data_cleanup_adp`.`t_cleanup_run_task` (
  `f_id`             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '自增主键',
  `f_run_id`         VARCHAR(128)    CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL COMMENT '所属执行 ID，对应 t_cleanup_run.f_run_id',
  `f_task_id`        VARCHAR(64)     CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL COMMENT 'values.yaml cleanup.tasks 的 key',
  `f_task_type`      VARCHAR(32)     CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT '' COMMENT '清理类型，如 mysql_by_id / es_index',
  `f_status`         VARCHAR(16)     CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT 'PENDING' COMMENT 'PENDING / RUNNING / SUCCESS / TIMEOUT / SKIPPED / FAILED',
  `f_retention_days` INT UNSIGNED    NOT NULL DEFAULT 0 COMMENT '本次使用的保留天数',
  `f_threshold`      VARCHAR(32)     CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL DEFAULT '' COMMENT '本次清理的时间阈值（早于该时间的数据被清理），ES 为 UTC 日期 YYYYMMDD',
  `f_scanned`        BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '扫描条数（不适用时为 0）',
  `f_deleted`        BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '删除/处理条数；任务失败时为失败前已完成的条数',
  `f_error_message`  TEXT            CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci COMMENT '失败原因',
  `f_start_time`     DATETIME        NULL DEFAULT NULL COMMENT '任务开始时间',
  `f_end_time`       DATETIME        NULL DEFAULT NULL COMMENT '任务结束时间',
  `f_create_time`    DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '记录创建时间',
  `f_update_time`    DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '记录更新时间',
  PRIMARY KEY (`f_id`),
  UNIQUE KEY `uk_run_task` (`f_run_id`, `f_task_id`),
  KEY `idx_task_time`   (`f_task_id`, `f_create_time`),
  KEY `idx_create_time` (`f_create_time`)
) ENGINE = InnoDB AUTO_INCREMENT = 1 DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_general_ci COMMENT = '数据清理任务级执行记录表';
