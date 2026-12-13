{{- define "lab4.selector" -}}
app.kubernetes.io/instance: {{ .root.Release.Name | quote }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "lab4.labels" -}}
{{ include "lab4.selector" . }}
app.kubernetes.io/name: {{ .root.Chart.Name }}
app.kubernetes.io/part-of: team-v-lab4
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
{{- end }}
