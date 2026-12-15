{{- define "car-vault-sync.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: car-service-tracker
{{- end }}

{{/* The environment, checked. */}}
{{- define "car-vault-sync.environment" -}}
{{- $env := required "environment is required (staging or production)" .Values.environment -}}
{{- if not (has $env (list "staging" "production")) -}}
{{- fail (printf "environment must be staging or production, not %q" $env) -}}
{{- end -}}
{{- $env -}}
{{- end }}
