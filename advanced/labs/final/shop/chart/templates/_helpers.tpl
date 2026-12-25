{{- define "shop.image" -}}
{{- if .root.Values.image.registry }}{{ .root.Values.image.registry }}/{{ .name }}{{ else }}shop-{{ .name }}{{ end }}:{{ .root.Values.image.tag }}
{{- end }}

{{- define "shop.labels" -}}
app.kubernetes.io/part-of: shop
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/* Общая часть подов API и обработчика */}}
{{- define "shop.backend" -}}
image: {{ include "shop.image" (dict "root" . "name" "backend") }}
imagePullPolicy: {{ .Values.image.pullPolicy }}
envFrom:
  - configMapRef: { name: {{ .Release.Name }}-config }
env:
  - name: DB_PASSWORD
    valueFrom: { secretKeyRef: { name: {{ .Release.Name }}-db, key: password } }
  - name: DATABASE_URL
    value: postgresql://shop:$(DB_PASSWORD)@{{ .Release.Name }}-db:5432/shop
ports: [{ name: http, containerPort: 8000 }]
securityContext:
  allowPrivilegeEscalation: false
  capabilities: { drop: [ALL] }
resources: {{- toYaml .Values.resources | nindent 2 }}
{{- end }}

{{- define "shop.podMeta" -}}
annotations:
  checksum/config: {{ include (print .Template.BasePath "/config.yaml") . | sha256sum }}
  prometheus.io/scrape: "true"
  prometheus.io/port: "8000"
{{- end }}

{{- define "shop.pull" -}}
{{- if .Values.image.password }}
imagePullSecrets: [{ name: {{ .Release.Name }}-registry }]
{{- end }}
{{- end }}
