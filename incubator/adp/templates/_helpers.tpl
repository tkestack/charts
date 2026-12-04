{{/*
Expand the name of the chart.
*/}}
{{- define "adp.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "adp.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "adp.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Common labels
*/}}
{{- define "adp.labels" -}}
helm.sh/chart: {{ include "adp.chart" . }}
{{ include "adp.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{/*
Selector labels
*/}}
{{- define "adp.selectorLabels" -}}
app.kubernetes.io/name: {{ include "adp.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
判断是否需要 initContainer（服务间依赖检查的总闸）
默认：检测节点 label 中是否包含 "tke.cloud.tencent"（TKE 环境自动启用）。

全局开关 global.dependencyCheck.enabled：
  - 未设置（默认）        → 保持原有按节点标签自动探测的行为（正式发版/生产安全默认）
  - 显式设置为 false      → 强制不注入 wait-for-dependencies initContainer，
                            解除服务间启动依赖，各服务可独立更新、不等待上游
                            （开发阶段由流水线 adp-cd.py 默认下发 ADP_DEP_CHECK_ENABLED=false）
该 helper 被 dependencyChecker.volumes / dependencyChecker.initContainer /
serviceaccount_reader.yaml / 各 Deployment 的 serviceAccountName 以及 Makefile 批量注入复用，
故此处集中控制即可全局生效。
这是一个全局 helper 函数，可以被所有子 chart 使用
*/}}
{{- define "needInitContainer" -}}
{{- $depCheck := true -}}
{{- if .Values.global -}}
  {{- if hasKey .Values.global "dependencyCheck" -}}
    {{- if hasKey .Values.global.dependencyCheck "enabled" -}}
      {{- $depCheck = .Values.global.dependencyCheck.enabled -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if eq (toString $depCheck) "false" -}}
false
{{- else -}}
{{- $needInit := false -}}
{{- $nodes := lookup "v1" "Node" "" "" -}}
{{- if $nodes -}}
  {{- range $nodes.items -}}
    {{- range $key, $value := .metadata.labels -}}
      {{- if contains "tke.cloud.tencent" $key -}}
        {{- $needInit = true -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if $needInit -}}
true
{{- else -}}
false
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
获取 ProductType 值
TKE 环境返回 1，其他环境返回 2
这是一个全局 helper 函数，可以被所有子 chart 使用
*/}}
{{- define "getProductType" -}}
{{- $isTKE := false -}}
{{- $nodes := lookup "v1" "Node" "" "" -}}
{{- if $nodes -}}
  {{- range $nodes.items -}}
    {{- range $key, $value := .metadata.labels -}}
      {{- if contains "tke.cloud.tencent" $key -}}
        {{- $isTKE = true -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if $isTKE -}}
1
{{- else -}}
2
{{- end -}}
{{- end -}}

{{/*
依赖检查器 - Volumes 模板
用于挂载依赖检查脚本和 helmfile 配置
使用方式：{{- include "dependencyChecker.volumes" . | nindent 8 }}
*/}}
{{- define "dependencyChecker.volumes" -}}
{{- if eq (include "needInitContainer" .) "true" }}
- name: dependency-checker-script
  configMap:
    name: dependency-checker-script
    defaultMode: 0755
- name: helmfile-config
  configMap:
    name: helmfile-config
{{- end }}
{{- end -}}

{{/*
依赖检查器 - InitContainer 模板
用于等待依赖项就绪
使用方式：{{- include "dependencyChecker.initContainer" . | nindent 8 }}
*/}}
{{- define "dependencyChecker.initContainer" -}}
{{- if eq (include "needInitContainer" .) "true" }}
- name: wait-for-dependencies
  image: {{ .Values.global.imageRegistry }}/tke-market/kubectl:20260130
  env:
    - name: RELEASE_NAME
      value: "{{ .Values.helmfileReleaseName | default .Chart.Name }}"
    - name: NAMESPACE
      value: "{{ .Release.Namespace }}"
  command:
    - /bin/bash
    - /scripts/check-dependencies.sh
  volumeMounts:
    - name: dependency-checker-script
      mountPath: /scripts
    - name: helmfile-config
      mountPath: /helmfile
{{- end }}
{{- end -}}

{{/*
TPS 依赖检查器 - InitContainer（跨命名空间版）
与 dependencyChecker.initContainer 的唯一差异：NAMESPACE 由参数指定（TPS 组件部署在
opentelemetry/services，而非 .Release.Namespace），配套的 helmfile-config /
dependency-checker-script ConfigMap 副本由 templates/tps-namespaces.yaml 创建。
使用方式：{{- include "tpsDependencyChecker.initContainer" (dict "context" . "namespace" "opentelemetry") | nindent 8 }}
*/}}
{{- define "tpsDependencyChecker.initContainer" -}}
{{- if eq (include "needInitContainer" .context) "true" }}
- name: wait-for-dependencies
  image: {{ .Values.global.imageRegistry }}/tke-market/kubectl:20260130
  env:
    - name: RELEASE_NAME
      value: "{{ .context.Values.helmfileReleaseName | default .context.Chart.Name }}"
    - name: NAMESPACE
      value: "{{ .namespace }}"
  command:
    - /bin/bash
    - /scripts/check-dependencies.sh
  volumeMounts:
    - name: dependency-checker-script
      mountPath: /scripts
    - name: helmfile-config
      mountPath: /helmfile
{{- end }}
{{- end -}}

{{/*
生成 ADP Channel UUID
TKE 环境格式: ${yyyyMMddHHmmss}-tke-${集群UUID}
非 TKE 环境返回空字符串
首次安装时生成，后续 upgrade 时从已有 ConfigMap 中复用旧值，保证值不变
*/}}
{{- define "getChannelUUID" -}}
{{- $isTKE := false -}}
{{- $nodes := lookup "v1" "Node" "" "" -}}
{{- if $nodes -}}
  {{- range $nodes.items -}}
    {{- range $key, $value := .metadata.labels -}}
      {{- if contains "tke.cloud.tencent" $key -}}
        {{- $isTKE = true -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if $isTKE -}}
  {{- $existing := lookup "v1" "ConfigMap" .Release.Namespace "adp-channel-uuid" -}}
  {{- if and $existing $existing.data (index $existing.data "uuid") -}}
    {{- index $existing.data "uuid" -}}
  {{- else -}}
    {{- $ns := lookup "v1" "Namespace" "" "kube-system" -}}
    {{- if $ns -}}
      {{- now | date "20060102150405" }}-tke-{{ $ns.metadata.uid -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- end -}}

{{/*
获取公有云计费账号 UIN
由 values.yaml 的 global.channelUin 配置，避免在服务 Deployment 中写死。
*/}}
{{- define "getChannelUin" -}}
{{- .Values.global.channelUin | default "" | toString -}}
{{- end -}}

{{/*
解析镜像 URL：对 values.yaml 中包含 {{ .Values.global.imageRegistry }} 等模板语法的 url 做二次渲染
使用方式：image: {{ include "resolveImageUrl" (dict "url" (index .Values.images "xxx").url "context" .) }}
*/}}
{{- define "resolveImageUrl" -}}
{{- tpl .url .context -}}
{{- end -}}

{{/*
等待 infra-credentials Secret 就绪 —— InitContainer 模板

仅在 Vault 模式（global.secrets.provider == "vault"）下注入。
背景：Vault 模式下 Helm 在 -20 创建的是 ExternalSecret（CRD），Helm 对 CRD 视为"创建即 ready"，
     不会等待 ESO 异步生成 Secret，故需由 initContainer 在 Pod 内部阻塞等待。

使用方式：{{- include "waitInfraCredentials.initContainer" . | nindent 8 }}
*/}}
{{- define "waitInfraCredentials.initContainer" -}}
{{- if eq .Values.global.secrets.provider "vault" }}
- name: wait-infra-credentials
  image: {{ .Values.global.imageRegistry }}/tke-market/kubectl:20260130
  imagePullPolicy: IfNotPresent
  env:
    - name: NAMESPACE
      value: "{{ .Release.Namespace }}"
    - name: SECRET_NAME
      value: "infra-credentials"
    - name: WAIT_TIMEOUT
      value: {{ .Values.global.secrets.vault.waitTimeout | default "300" | quote }}
  command:
    - /bin/bash
    - -c
    - |
      set -e
      echo "[wait-infra-credentials] 等待 Secret ${SECRET_NAME} 就绪（超时 ${WAIT_TIMEOUT}s）"
      # 仅判断 Secret 存在是不够的：客户若漏填某个 Vault key，Secret 会存在但字段不全
      REQUIRED_KEYS="INFRA_MIDDLEWARES_DB_0_PASSWORD INFRA_MIDDLEWARES_REDIS_0_PASSWORD INFRA_MIDDLEWARES_ES_0_PASSWORD"
      elapsed=0
      while [ "$elapsed" -lt "$WAIT_TIMEOUT" ]; do
        data=$(kubectl -n "$NAMESPACE" get secret "$SECRET_NAME" -o jsonpath='{.data}' 2>/dev/null || echo "")
        if [ -n "$data" ]; then
          missing=""
          for k in $REQUIRED_KEYS; do
            echo "$data" | grep -q "$k" || missing="$missing $k"
          done
          if [ -z "$missing" ]; then
            echo "[wait-infra-credentials] Secret 就绪，耗时 ${elapsed}s"
            exit 0
          fi
          echo "[wait-infra-credentials] Secret 已存在但缺少 key:${missing}（已用 ${elapsed}s）"
        else
          echo "[wait-infra-credentials] Secret 尚未创建，等待中（已用 ${elapsed}s）"
        fi
        sleep 3
        elapsed=$((elapsed + 3))
      done
      echo "[wait-infra-credentials] 超时：${WAIT_TIMEOUT}s 内 Secret 未就绪" >&2
      echo "排查：1) Vault 地址 / K8s Auth 角色 2) kubectl get externalsecret 3) ESO 组件日志" >&2
      kubectl -n "$NAMESPACE" get externalsecret 2>/dev/null || true
      exit 1
{{- end }}
{{- end -}}

{{/*
=============================================================
reloader.autoAnnotation —— Reloader 自动触发注解

作用：
  给 Deployment/StatefulSet/DaemonSet 的 metadata.annotations 注入
    reloader.stakater.com/auto: "true"
  集群中的 Reloader 控制器会自动追踪该 workload 引用的所有 ConfigMap/Secret，
  内容变化时 patch pod template annotation 触发 rollout。

触发语义（精确追踪、非全站抖动）：
  - envFrom.configMapRef/secretRef
  - env.valueFrom.configMapKeyRef/secretKeyRef
  - volumes.configMap/secret
  只有本 workload 真实引用的 CM/Secret 变化才会触发本 workload rollout。

设计说明：
  Reloader 是基础设施能力（类 ESO），默认全局启用，不通过 values.yaml 暴露开关。
  Reloader 组件是否部署由 helmfile 的 RELOADER_ENABLED 环境变量控制（默认 true）。
  即便控制器未部署，本注解无害无效（不会导致业务 Pod 启动失败）。

使用方式（在 Deployment/STS/DS 的 metadata.annotations 下）：
  annotations:
    {{- include "reloader.autoAnnotation" . | nindent 4 }}
    其他-annotation: xxx

注意事项：
  1. 仅用于 Deployment/StatefulSet/DaemonSet；Job/CronJob 不支持（且不应重启）
  2. 替换现有显式 configmap.reloader.stakater.com/reload: "xxx" 注解
=============================================================
*/}}
{{- define "reloader.autoAnnotation" -}}
reloader.stakater.com/auto: "true"
{{- end -}}
