{{- define "cloudcost-analyzer.labels" -}}
app.kubernetes.io/name: {{ .name }}
{{- with .partOf }}
app.kubernetes.io/part-of: {{ . }}
{{- end }}
{{- end }}

{{- define "cloudcost-analyzer.selectorLabels" -}}
app.kubernetes.io/name: {{ . }}
{{- end }}
