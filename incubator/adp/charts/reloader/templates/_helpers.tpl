{{/*
是否启用 Reloader（chart 内部开关，供开发/测试时快速关停）
默认 true。生产部署一般通过 helmfile 的 RELOADER_ENABLED 环境变量控制 release 是否安装。
*/}}
{{- define "reloader.isEnabled" -}}
{{- if hasKey .Values "enabled" -}}
{{- .Values.enabled -}}
{{- else -}}
{{- true -}}
{{- end -}}
{{- end -}}

{{/*
命名空间：默认跟随 release namespace（与其他 60 个业务 release 一致）
若 chart values 显式指定 namespace，则优先使用（预留给客户强合规场景，例如"必须部署在独立 NS"）
*/}}
{{- define "reloader.namespace" -}}
{{- .Values.namespace | default .Release.Namespace -}}
{{- end -}}

{{/*
标准 labels
*/}}
{{- define "reloader.labels" -}}
app: reloader
app.kubernetes.io/name: reloader
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
Selector labels（selector.matchLabels / Service.selector 使用，仅稳定可哈希字段，不含 managed-by）
*/}}
{{- define "reloader.selectorLabels" -}}
app: reloader
app.kubernetes.io/name: reloader
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}
