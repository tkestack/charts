{{/*
Helper functions for multi-service SQL import
*/}}

{{/*
cross-up 公共环境变量（init / upgrade / post-upgrade 共用）
注意：内容从列 0 开始，由调用方通过 nindent 控制缩进
使用方式：{{- include "dataInit.commonEnv" . | nindent 10 }}
*/}}
{{- define "dataInit.commonEnv" -}}
- name: IS_UPGRADE
  value: {{ dig "is_upgrade" false .Values.global | toString | quote }}
- name: DEPLOY_REGION
  value: _public
- name: INSTALL_NS
  value: {{ .Release.Namespace }}
# ---------- helm release identity（Phase 3 baseliner 需要）----------
# baseliner (after_success 阶段) 通过读取 K8s Secret
# sh.helm.release.v1.<release>.v<N> 拿到本次交付的 chart rendered manifest
# 作为下一次升级 3-way merge 的 BASE。它需要知道 release 名字才能构造
# label selector `owner=helm,name=<release>` 列出所有 rev 的 secret。
# 直接注入 .Release.Name 是权威源，避免在 baseliner 里搞"扫 ns 里唯一
# helm release"这种脆弱的探测逻辑。
- name: ADP_HELM_RELEASE
  value: {{ .Release.Name | quote }}
# ---------- 应用基础URL（第三方插件 MCP 服务器地址） ----------
- name: APP_BASE_URL
  value: {{ printf "%s://%s" (.Values.global.scheme | default "http") (.Values.global.clb | default "") | quote }}
# ---------- ADP apikey ----------
- name: ADP_API_KEY
  value: "{{ dig "modelServices" "adp" "apiKey" "" .Values.global }}"
- name: HUNYUAN_API_KEY
  value: "{{ dig "modelServices" "hunyuan" "apiKey" "" .Values.global }}"
# ---------- MySQL ----------
- name: DB_HOST
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_DB_0_HOST
      optional: true
- name: DB_PORT
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_DB_0_PORT
      optional: true
- name: DB_USER
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_DB_0_USER
      optional: true
- name: DB_PASSWORD
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_DB_0_PASSWORD
      optional: true
- name: DB_SCHEMA
  value: "{{ .Values.global.components.db.providerType | default "mysql" }}"
- name: DISABLE_SHARDKEY
  value: "{{ eq .Values.global.components.db.providerType "tdsql" | ternary "false" "true" }}"
# ---------- Elasticsearch ----------
- name: ES_HOST
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_ES_0_HOSTS
      optional: true
- name: ES_PORT
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_ES_0_PORT
      optional: true
- name: ES_USERNAME
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_ES_0_USER
      optional: true
- name: ES_PASSWORD
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_ES_0_PASSWORD
      optional: true
- name: ES_SCHEME
  value: "http"
# ---------- Redis ----------
- name: REDIS_HOST
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_REDIS_0_HOSTS
      optional: true
- name: REDIS_PORT
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_REDIS_0_PORT
      optional: true
- name: REDIS_PASSWORD
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_REDIS_0_PASSWORD
      optional: true
# ---------- S3 对象存储 ----------
- name: S3_PROVIDER
  value: "{{ .Values.global.components.s3.providerType }}"
- name: S3_HOST
  value: {{ include "ex.s3_host" . | trim | quote }}
- name: S3_RESOURCE_URL
  value: {{ include "ex.s3_resource_url" . | trim | quote }}
{{/*
     S3_REGION: 显式注入 region 字符串，供 baseliner 等下游工具在无法/不愿从
     S3_HOST 解析出 region 时直接使用。走 chart 权威字段
     .Values.global.components.s3.cos.region，避免 baseliner 在客户不同的
     host 命名前缀（公网 cos.、VPC 内网 cos-internal.、自定义前缀）之间
     还要各自适配解析。
     仅在 cos providerType 下有意义；minio/csp 场景保留空字符串。
*/}}
- name: S3_REGION
  value: {{ if eq .Values.global.components.s3.providerType "cos" }}{{ .Values.global.components.s3.cos.region | quote }}{{ else }}""{{ end }}
{{- if .Values.global.components.s3.cos.enableSts }}
# STS 模式：注入 STS 主凭证。INFRA_MIDDLEWARES_CLOUDCREDENTIALS_SECRETID/KEY 在此模式下已被
# infra-credentials Secret 置空，data-init 需读取 ADP_ASSUME_ROLE_SECRET_ID/KEY
# 才能拿到真正的主凭证，用于调 STS 换临时凭证并访问 COS。
- name: S3_ACCESS_KEY
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: ADP_ASSUME_ROLE_SECRET_ID
      optional: true
- name: S3_SECRET_KEY
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: ADP_ASSUME_ROLE_SECRET_KEY
      optional: true
{{- else if eq .Values.global.components.s3.providerType "cos" }}
# COS 长期 AK：从 infra-credentials 读取（避免明文出现在 Pod spec）
- name: S3_ACCESS_KEY
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_CLOUDCREDENTIALS_SECRETID
      optional: true
- name: S3_SECRET_KEY
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_CLOUDCREDENTIALS_SECRETKEY
      optional: true
{{- else }}
# minio / csp：其 AK/SK 未纳入 infra-credentials，仍从 values.yaml 明文注入
- name: S3_ACCESS_KEY
  value: {{ include "ex.s3_AK" . | trim | quote }}
- name: S3_SECRET_KEY
  value: {{ include "ex.s3_SK" . | trim | quote }}
{{- end }}
- name: S3_BUCKET_NAME
  value: {{ include "ex.s3_bucket" . | trim | quote }}
- name: S3_RESOURCE_DIR
  value: "{{ .Values.resourcesDir }}"
- name: S3_ENABLE_PROXY
  value: "{{ .Values.global.components.s3.enableProxy | default false }}"
# ---------- 对象存储资源域名（post_upgrade 中 S3_RESOURCE_HOST_PLACEHOLDER 的注入值）----------
# 与 ex.s3_resource_url 同源：COS 时为 bucket.cos.region.domain，
# 供 v4050_fix_skill_default_icon 等步骤的 replacements 把
# SQL 中 https://S3_RESOURCE_HOST_PLACEHOLDER/... 的域名替换为当前环境的对象存储资源域名。
- name: S3_RESOURCE_HOST
  value: {{ include "ex.s3_icon_domain" . | trim | quote }}
# ---------- 向量数据库 (VDB) ----------
{{- $vdbList := dig "vdb" (list) .Values.global.components | default (list) }}
{{- if gt (len $vdbList) 0 }}
{{- $vdb0 := index $vdbList 0 }}
- name: ENABLE_VDB
  value: {{ $vdb0.enabled | default true | toString | quote }}
{{- if ne ($vdb0.enabled | default true | toString) "false" }}
- name: VDB_ADDR
  value: {{ $vdb0.addr | quote }}
- name: VDB_ACCOUNT
  value: {{ $vdb0.account | quote }}
- name: VDB_APIKEY
  value: {{ $vdb0.apiKey | quote }}
- name: VDB_DATABASES
  value: "db-vdb-0,db-vdb-1,db-vdb-2,db-vdb-3,db-vdb-4"
{{- end }}
{{- else }}
- name: ENABLE_VDB
  value: "false"
{{- end }}
# ---------- Kafka ----------
# 用于 initialize_kafka_topics 步骤：按 initialization/kafka/<version>/topics.csv
# 幂等创建/补齐 topic。
# 兼容三种情况：
#   1) global.components.kafka 未配置        -> ENABLE_KAFKA=false，脚本整段跳过
#   2) global.components.kafka.disabled=true -> ENABLE_KAFKA=false
#   3) 其他                                  -> ENABLE_KAFKA=true 并注入 KAFKA_BOOTSTRAP_SERVERS
{{- if and (hasKey .Values.global.components "kafka") (ne (dig "kafka" "disabled" false .Values.global.components | toString) "true") }}
- name: ENABLE_KAFKA
  value: "true"
- name: KAFKA_HOST
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_KAFKA_0_HOSTS
      optional: true
- name: KAFKA_PORT
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_KAFKA_0_PORT
      optional: true
# 由上方 KAFKA_HOST / KAFKA_PORT（均取自 infra-credentials）拼装，
# 保证与业务服务使用同一来源，避免 values.yaml 与 Secret 两处取值不一致。
- name: KAFKA_BOOTSTRAP_SERVERS
  value: "$(KAFKA_HOST):$(KAFKA_PORT)"
# 版本目录跟随 targetVersion（与 init/upgrade 计划同一口径），
# 不再硬编码：4220 需要 initialization/kafka/v4.2.2.0/topics.csv
# （含 oneid 事件/canal 同步、计量上报等新增 topic），硬编码 v4.0.3
# 会导致新清单缺失、且老清单不在 4220 镜像中而整步跳过。
- name: KAFKA_VERSION_DIR
  value: {{ .Values.targetVersion | quote }}
{{- else }}
- name: ENABLE_KAFKA
  value: "false"
{{- end }}
# ---------- ClickHouse ----------
{{- if eq (dig "clickhouse" "disabled" false .Values.global.components | toString) "true" }}
- name: ENABLE_CLICKHOUSE
  value: "false"
{{- else }}
- name: ENABLE_CLICKHOUSE
  value: "true"
- name: CH_HOST
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_CLICKHOUSE_0_HOSTS
      optional: true
- name: CH_PORT
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_CLICKHOUSE_0_PORT
      optional: true
- name: CH_USER
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_CLICKHOUSE_0_USER
      optional: true
- name: CH_PASSWORD
  valueFrom:
    secretKeyRef:
      name: infra-credentials
      key: INFRA_MIDDLEWARES_CLICKHOUSE_0_PASSWORD
      optional: true
- name: CH_CLUSTER
  value: "{{ .Values.global.components.clickhouse.cluster | default "default_cluster" }}"
{{- end }}
# ---------- 微信第三方平台信息 ----------
- name: WECHAT_COMPONENT_APP_ID
  value: {{ index .Values.global.wechat.componentAppId | quote }}
- name: WECHAT_COMPONENT_APP_SECRET
  value: {{ index .Values.global.wechat.componentAppSecret | quote }}
- name: WECHAT_COMPONENT_TOKEN
  value: {{ index .Values.global.wechat.componentToken | quote }}
- name: WECHAT_COMPONENT_AES_KEY
  value: {{ index .Values.global.wechat.componentAesKey | quote }}
{{- end -}}

{{- define "ex.s3_host" -}}
    {{- if eq .Values.global.components.s3.providerType "minio" -}}
        {{ .Values.global.components.s3.minio.host }}
    {{- else if eq .Values.global.components.s3.providerType "csp" -}}
        {{ .Values.global.components.s3.csp.host }}
    {{- else if eq .Values.global.components.s3.providerType "cos" -}}
        cos.{{ .Values.global.components.s3.cos.region }}.{{.Values.global.components.s3.cos.domain}}
    {{- else -}}
        fail "we don not support this type objectstorage"
    {{- end -}}
{{- end -}}

{{- define "ex.s3_resource_url" -}}
    {{- $prefix := .Values.resourcesDir | default "" -}}
    {{- if eq .Values.global.components.s3.providerType "minio" -}}
        {{- if $prefix -}}
            https://{{ .Values.global.components.s3.minio.host }}/{{ $prefix }}
        {{- else -}}
            https://{{ .Values.global.components.s3.minio.host }}
        {{- end -}}
    {{- else if eq .Values.global.components.s3.providerType "csp" -}}
        {{- if $prefix -}}
            https://{{ .Values.global.components.s3.csp.host }}/{{ $prefix }}
        {{- else -}}
            https://{{ .Values.global.components.s3.csp.host }}
        {{- end -}}
    {{- else if eq .Values.global.components.s3.providerType "cos" -}}
        {{- if $prefix -}}
            https://{{ .Values.global.components.s3.cos.bucket }}.cos.{{ .Values.global.components.s3.cos.region }}.{{.Values.global.components.s3.cos.domain}}/{{ $prefix }}
        {{- else -}}
            https://{{ .Values.global.components.s3.cos.bucket }}.cos.{{ .Values.global.components.s3.cos.region }}.{{.Values.global.components.s3.cos.domain}}
        {{- end -}}
    {{- else -}}
        fail "we don not support this type objectstorage"
    {{- end -}}
{{- end -}}

{{- define "ex.s3_icon_domain" -}}
    {{- if eq .Values.global.components.s3.providerType "cos" -}}
        {{ .Values.global.components.s3.cos.bucket }}.cos.{{ .Values.global.components.s3.cos.region }}.{{ .Values.global.components.s3.cos.domain }}
    {{- else if eq .Values.global.components.s3.providerType "minio" -}}
        {{ .Values.global.components.s3.minio.host }}
    {{- else if eq .Values.global.components.s3.providerType "csp" -}}
        {{ .Values.global.components.s3.csp.host }}
    {{- else -}}
        fail "we don not support this type objectstorage"
    {{- end -}}
{{- end -}}

{{- define "ex.s3_endpoint" -}}
    {{- if eq .Values.global.components.s3.providerType "minio" -}}
        {{ .Values.global.components.s3.minio.host }}
    {{- else if eq .Values.global.components.s3.providerType "csp" -}}
        {{ .Values.global.components.s3.csp.host }}
    {{- else if eq .Values.global.components.s3.providerType "cos" -}}
        cos.{{ .Values.global.components.s3.cos.region }}.{{.Values.global.components.s3.cos.domain}}
    {{- else -}}
        fail "we don not support this type objectstorage"
    {{- end -}}
{{- end -}}

{{- define "ex.s3_AK" -}}
    {{- if eq .Values.global.components.s3.providerType "minio" -}}
        {{ .Values.global.components.s3.minio.accessKey }}
    {{- else if eq .Values.global.components.s3.providerType "csp" -}}
        {{ .Values.global.components.s3.csp.accessKey }}
    {{- else if eq .Values.global.components.s3.providerType "cos" -}}
        {{ .Values.global.components.s3.cos.secretId }}
    {{- else -}}
        fail "we don not support this type objectstorage"
    {{- end -}}
{{- end -}}

{{- define "ex.s3_SK" -}}
    {{- if eq .Values.global.components.s3.providerType "minio" -}}
        {{ .Values.global.components.s3.minio.secretKey }}
    {{- else if eq .Values.global.components.s3.providerType "csp" -}}
        {{ .Values.global.components.s3.csp.secretKey }}
    {{- else if eq .Values.global.components.s3.providerType "cos" -}}
        {{ .Values.global.components.s3.cos.secretKey }}
    {{- else -}}
        fail "we don not support this type objectstorage"
    {{- end -}}
{{- end -}}

{{- define "ex.s3_bucket" -}}
    {{- if eq .Values.global.components.s3.providerType "minio" -}}
        {{ .Values.global.components.s3.minio.bucket }}
    {{- else if eq .Values.global.components.s3.providerType "csp" -}}
        {{ .Values.global.components.s3.csp.bucket }}
    {{- else if eq .Values.global.components.s3.providerType "cos" -}}
        {{ .Values.global.components.s3.cos.bucket }}
    {{- else -}}
        fail "we don not support this type objectstorage"
    {{- end -}}
{{- end -}}