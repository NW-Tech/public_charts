{{/*
Expand the name of the chart.
*/}}
{{- define "app.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" | lower }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "app.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" | lower }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" | lower }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" | lower }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "app.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" | lower }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "app.labels" -}}
helm.sh/chart: {{ include "app.chart" . }}
{{ include "app.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "app.selectorLabels" -}}
app.kubernetes.io/name: {{ include "app.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
app.kubernetes.io/name of every worker pod. Distinct from app.name, so worker
pods stay out of every app.selectorLabels selector.
*/}}
{{- define "app.workerAppName" -}}
{{- include "app.name" . | trunc 56 | trimSuffix "-" }}-worker
{{- end }}

{{/*
Selector labels of a worker. Call with `(dict "root" $ "name" <worker name>)`.
*/}}
{{- define "app.workerSelectorLabels" -}}
app.kubernetes.io/name: {{ include "app.workerAppName" .root }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/component: worker
python-app.io/worker: {{ .name }}
{{- end }}

{{/*
Common labels of a worker. Call with `(dict "root" $ "name" <worker name>)`.
*/}}
{{- define "app.workerLabels" -}}
helm.sh/chart: {{ include "app.chart" .root }}
{{ include "app.workerSelectorLabels" . }}
{{- if .root.Chart.AppVersion }}
app.kubernetes.io/version: {{ .root.Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
{{- end }}

{{/*
Pod spec of a worker before its overrides. Call with `(dict "root" $ "name" <worker name>)`.
*/}}
{{- define "app.workerPodSpec" -}}
{{ include "app.podSpecBase" .root }}
containers:
  - name: {{ .name }}
    {{- include "app.containerBase" .root | nindent 4 }}
{{- with .root.Values.nodeAffinity }}
affinity:
  nodeAffinity:
    {{- toYaml . | nindent 4 }}
{{- end }}
{{- end }}

{{/*
Shared envFrom list items: the configMap, the celery-urls secret (when celery
credentials are set), and one secretRef per .Values.secrets.data entry.
*/}}
{{- define "app.envFrom" -}}
- configMapRef:
    name: {{ include "app.fullname" . }}-configmap
{{- if and .Values.secrets.enabled (hasKey .Values.secrets.data "celery-credentials") (hasKey (index .Values.secrets.data "celery-credentials") "CELERY_BROKER_PASSWORD") (hasKey (index .Values.secrets.data "celery-credentials") "CELERY_BACKEND_PASSWORD") }}
- secretRef:
    name: {{ include "app.fullname" . }}-celery-urls
{{- end }}
{{- if .Values.secrets.enabled }}
{{- range $secretName, $_ := .Values.secrets.data }}
- secretRef:
    name: {{ include "app.fullname" $ }}-{{ $secretName }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Shared pod template annotations: podAnnotations, plus a checksum of the file
secrets so pods roll when one changes. Renders nothing when empty.
*/}}
{{- define "app.podAnnotations" -}}
{{- with .Values.podAnnotations }}
{{ toYaml . }}
{{- end }}
{{- if .Values.fileSecrets.enabled }}
checksum/file-secrets: {{ include (print .Template.BasePath "/file-secret.yaml") . | sha256sum }}
{{- end }}
{{- end }}

{{/*
Shared container `env:` block from the fileSecrets env; renders nothing when empty.
*/}}
{{- define "app.fileSecretsEnv" -}}
{{- $items := dict -}}
{{- if .Values.fileSecrets.enabled -}}
{{- range $name, $spec := .Values.fileSecrets.data -}}
{{- range $k, $v := ($spec.env | default dict) -}}
{{- $_ := set $items $k $v -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- if gt (len $items) 0 }}
env:
{{- range $k, $v := $items }}
  - name: {{ $k }}
    value: {{ $v | quote }}
{{- end }}
{{- end -}}
{{- end }}

{{/*
Shared fileSecrets volumeMounts list items.
*/}}
{{- define "app.fileSecretsVolumeMounts" -}}
{{- range $name, $spec := .Values.fileSecrets.data }}
- name: file-secret-{{ $name }}
  mountPath: {{ $spec.mountPath }}
  readOnly: true
{{- end }}
{{- end }}

{{/*
Shared fileSecrets pod volumes list items.
*/}}
{{- define "app.fileSecretsVolumes" -}}
{{- range $name, $spec := .Values.fileSecrets.data }}
- name: file-secret-{{ $name }}
  secret:
    secretName: {{ include "app.fullname" $ }}-{{ $name }}
    defaultMode: {{ $spec.defaultMode | default 0400 }}
    items:
      - key: {{ $spec.filename }}
        path: {{ $spec.filename }}
{{- end }}
{{- end }}

{{/*
Shared pod spec fields: everything but containers and affinity.
*/}}
{{- define "app.podSpecBase" -}}
{{- with .Values.imagePullSecrets }}
imagePullSecrets:
  {{- toYaml . | nindent 2 }}
{{- end }}
serviceAccountName: {{ include "app.serviceAccountName" . }}
{{- if not .Values.hostUsers }}
hostUsers: false
{{- end }}
{{- if not .Values.serviceAccount.automount }}
automountServiceAccountToken: false
{{- end }}
securityContext:
  {{- toYaml .Values.podSecurityContext | nindent 2 }}
{{- $fileSecrets := and .Values.fileSecrets.enabled .Values.fileSecrets.data }}
{{- if or $fileSecrets .Values.volumes }}
volumes:
  {{- with .Values.volumes }}
  {{- toYaml . | nindent 2 }}
  {{- end }}
  {{- if $fileSecrets }}
  {{- include "app.fileSecretsVolumes" . | trim | nindent 2 }}
  {{- end }}
{{- end }}
{{- with .Values.nodeSelector }}
nodeSelector:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.tolerations }}
tolerations:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{/*
Shared container fields: everything but name, command, args, probes and resources.
*/}}
{{- define "app.containerBase" -}}
securityContext:
  {{- toYaml .Values.securityContext | nindent 2 }}
image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
imagePullPolicy: {{ .Values.image.pullPolicy }}
envFrom:
  {{- include "app.envFrom" . | nindent 2 }}
{{- with (include "app.fileSecretsEnv" . | trim) }}
{{ . }}
{{- end }}
{{- with .Values.ports }}
ports:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- $fileSecrets := and .Values.fileSecrets.enabled .Values.fileSecrets.data }}
{{- if or $fileSecrets .Values.volumeMounts }}
volumeMounts:
  {{- if $fileSecrets }}
  {{- include "app.fileSecretsVolumeMounts" . | trim | nindent 2 }}
  {{- end }}
  {{- with .Values.volumeMounts }}
  {{- toYaml . | nindent 2 }}
  {{- end }}
{{- end }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "app.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "app.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Validate PodDisruptionBudget configuration.
Called from pdb.yaml when podDisruptionBudget is enabled.
*/}}
{{- define "app.validatePdb" -}}

{{/* Determine effective replica count */}}
{{- $effectiveReplicas := int .Values.replicaCount }}
{{- if .Values.autoscaling.enabled }}
  {{- $effectiveReplicas = int .Values.autoscaling.minReplicas }}
{{- end }}

{{/* Validate: at least one of maxUnavailable or minAvailable must be set */}}
{{- if and (not (hasKey .Values.podDisruptionBudget "maxUnavailable")) (not (hasKey .Values.podDisruptionBudget "minAvailable")) }}
  {{ fail "podDisruptionBudget is enabled but neither maxUnavailable nor minAvailable is set. Please set exactly one." }}
{{- end }}

{{/* Validate: maxUnavailable and minAvailable are mutually exclusive */}}
{{- if and (hasKey .Values.podDisruptionBudget "maxUnavailable") (hasKey .Values.podDisruptionBudget "minAvailable") }}
  {{ fail "podDisruptionBudget: maxUnavailable and minAvailable are mutually exclusive. Please set only one." }}
{{- end }}

{{/* Validate maxUnavailable: replicaCount - maxUnavailable must be > 0 */}}
{{/* Numeric check handles both float64 (YAML values files) and int64 (--set flag) */}}
{{- if hasKey .Values.podDisruptionBudget "maxUnavailable" }}
  {{- if or (kindIs "float64" .Values.podDisruptionBudget.maxUnavailable) (kindIs "int64" .Values.podDisruptionBudget.maxUnavailable) }}
    {{- $maxUnavailable := int .Values.podDisruptionBudget.maxUnavailable }}
    {{- if le $maxUnavailable 0 }}
      {{ fail (printf "podDisruptionBudget.maxUnavailable must be a positive integer, got %d" $maxUnavailable) }}
    {{- end }}
    {{- if ge $maxUnavailable $effectiveReplicas }}
      {{ fail (printf "podDisruptionBudget.maxUnavailable (%d) must be strictly less than the effective replica count (%d). Difference must be > 0." $maxUnavailable $effectiveReplicas) }}
    {{- end }}
  {{- end }}
{{- end }}

{{/* Validate minAvailable: replicaCount - minAvailable must be > 0 */}}
{{- if hasKey .Values.podDisruptionBudget "minAvailable" }}
  {{- if or (kindIs "float64" .Values.podDisruptionBudget.minAvailable) (kindIs "int64" .Values.podDisruptionBudget.minAvailable) }}
    {{- $minAvailable := int .Values.podDisruptionBudget.minAvailable }}
    {{- if le $minAvailable 0 }}
      {{ fail (printf "podDisruptionBudget.minAvailable must be a positive integer, got %d" $minAvailable) }}
    {{- end }}
    {{- if ge $minAvailable $effectiveReplicas }}
      {{ fail (printf "podDisruptionBudget.minAvailable (%d) must be strictly less than the effective replica count (%d). Difference must be > 0." $minAvailable $effectiveReplicas) }}
    {{- end }}
  {{- end }}
{{- end }}

{{- end }}
