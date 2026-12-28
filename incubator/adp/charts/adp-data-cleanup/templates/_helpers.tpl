{{/*
  adp-data-cleanup - 通用标签
*/}}
{{- define "adp-data-cleanup.labels" -}}
app.kubernetes.io/name: adp-data-cleanup
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
release: {{ .Release.Name }}
heritage: {{ .Release.Service }}
{{- end -}}
