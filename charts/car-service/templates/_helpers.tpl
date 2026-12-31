{{/* Short name of the app. */}}
{{- define "car-service.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/* Full name used for Kubernetes objects. */}}
{{- define "car-service.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "car-service.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "car-service.selectorLabels" -}}
app.kubernetes.io/name: {{ include "car-service.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "car-service.labels" -}}
helm.sh/chart: {{ include "car-service.chart" . }}
{{ include "car-service.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: car-service-tracker
{{- end }}

{{/* Name of the Secret holding passwords and keys. */}}
{{- define "car-service.secretName" -}}
{{- default (printf "%s-secrets" (include "car-service.fullname" .)) .Values.secret.name }}
{{- end }}

{{/* Full image reference; the tag must be given at deploy time. */}}
{{- define "car-service.image" -}}
{{- printf "%s:%s" (required "image.repository is required" .Values.image.repository) (required "image.tag is required: pass --set-string image.tag=<commit sha>" .Values.image.tag | toString) }}
{{- end }}
