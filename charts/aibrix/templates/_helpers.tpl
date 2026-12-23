{{- define "aibrix.hasMutatingWebhooks" -}}
{{- $d := dict "found" false -}}
{{- range . -}}
  {{- if eq .type "mutating" -}}
    {{- $_ := set $d "found" true -}}
  {{- end -}}
{{- end -}}
{{- $d.found -}}
{{- end -}}

{{- define "aibrix.hasValidatingWebhooks" -}}
{{- $d := dict "found" false -}}
{{- range . -}}
  {{- if eq .type "validating" -}}
    {{- $_ := set $d "found" true -}}
  {{- end -}}
{{- end -}}
{{- $d.found -}}
{{- end }}

{{/*
Renders imagePullSecrets block
*/}}
{{- define "aibrix.imagePullSecrets" -}}
{{- $secrets := .componentSecrets | default .globalSecrets -}}
{{- if $secrets -}}
imagePullSecrets:
{{- toYaml $secrets | nindent 2 }}
{{- end -}}
{{- end -}}

{{/*
Expand the name of the chart.
*/}}
{{- define "aibrix.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "aibrix.fullname" -}}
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

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "aibrix.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "aibrix.labels" -}}
helm.sh/chart: {{ include "aibrix.chart" . }}
{{ include "aibrix.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "aibrix.selectorLabels" -}}
app.kubernetes.io/name: {{ include "aibrix.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the controller manager service account
*/}}
{{- define "aibrix.controllerManager.serviceAccountName" -}}
{{- if .Values.controllerManager.serviceAccount.create -}}
{{- .Values.controllerManager.serviceAccount.name | default (printf "%s-controller-manager" (include "aibrix.fullname" .)) -}}
{{- else -}}
{{- .Values.controllerManager.serviceAccount.name | default "default" -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the gateway plugin service account
*/}}
{{- define "aibrix.gatewayPlugin.serviceAccountName" -}}
{{- if .Values.gatewayPlugin.serviceAccount.create -}}
{{- .Values.gatewayPlugin.serviceAccount.name | default (printf "%s-gateway-plugin" (include "aibrix.fullname" .)) -}}
{{- else -}}
{{- .Values.gatewayPlugin.serviceAccount.name | default "default" -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the gpu optimizer service account
*/}}
{{- define "aibrix.gpuOptimizer.serviceAccountName" -}}
{{- if .Values.gpuOptimizer.serviceAccount.create -}}
{{- .Values.gpuOptimizer.serviceAccount.name | default (printf "%s-gpu-optimizer" (include "aibrix.fullname" .)) -}}
{{- else -}}
{{- .Values.gpuOptimizer.serviceAccount.name | default "default" -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the metadata service service account
*/}}
{{- define "aibrix.metadata.serviceAccountName" -}}
{{- if .Values.metadata.serviceAccount.create -}}
{{- .Values.metadata.serviceAccount.name | default (printf "%s-metadata-service" (include "aibrix.fullname" .)) -}}
{{- else -}}
{{- .Values.metadata.serviceAccount.name | default "default" -}}
{{- end -}}
{{- end -}}

{{- define "aibrix.gateway.routeConfigurationPatch" -}}
- type: type.googleapis.com/envoy.config.route.v3.RouteConfiguration
  name: {{ .root.Release.Namespace }}/{{ include "aibrix.fullname" .root }}-eg/{{ .listenerName }}
  operation:
    op: add
    path: "/virtual_hosts/0/routes/0"
    value:
      name: original_route
      match:
        prefix: "/"
        headers:
          - name: "routing-strategy"
            string_match:
              safe_regex:
                regex: ".*"
      route:
        cluster: original_destination_cluster
        timeout: {{ .root.Values.gateway.envoyPatchPolicy.route.timeout }}
        idle_timeout: {{ .root.Values.gateway.envoyPatchPolicy.route.idleTimeout }}
      typed_per_filter_config:
        "envoy.filters.http.ext_proc/envoyextensionpolicy/{{ .root.Release.Namespace }}/{{ include "aibrix.fullname" .root }}-gateway-plugins-extension-policy/extproc/0":
          "@type": "type.googleapis.com/envoy.config.route.v3.FilterConfig"
          config: {}
{{- end -}}

{{- define "aibrix.validateValues" -}}
{{- if and .Values.gatewayPlugin.auth.bearerToken (empty (trim .Values.gatewayPlugin.auth.bearerToken)) -}}
{{- fail "gatewayPlugin.auth.bearerToken must not contain only whitespace." -}}
{{- end -}}
{{- if and .Values.gateway.enable (not .Values.gateway.envoyAsSideCar) .Values.openTelemetry.enable (empty (trim .Values.openTelemetry.host)) (empty (trim .Values.openTelemetry.serviceName)) -}}
{{- fail "openTelemetry.enable requires openTelemetry.host or openTelemetry.serviceName." -}}
{{- end -}}

{{- if and .Values.gateway.enable .Values.gateway.envoyAsSideCar -}}
{{- fail "gateway.enable and gateway.envoyAsSideCar are mutually exclusive and cannot both be true." -}}
{{- end -}}

{{- if and .Values.gateway.enable (not .Values.gateway.envoyAsSideCar) -}}
{{- $httpEnabled := dig "http" "enabled" false .Values.gateway -}}
{{- $tlsEnabled := dig "tls" "enabled" false .Values.gateway -}}
{{- $tlsAutoGenerate := dig "tls" "autoGenerate" false .Values.gateway -}}
{{- $tlsHostname := dig "tls" "hostname" "" .Values.gateway -}}
{{- $tlsSecretName := dig "tls" "secretName" "" .Values.gateway -}}
{{- if and (not $httpEnabled) (not $tlsEnabled) -}}
{{- fail "at least one of gateway.http.enabled or gateway.tls.enabled must be true when gateway.enable=true and gateway.envoyAsSideCar=false." -}}
{{- end -}}
{{- if and $tlsEnabled (empty (trim $tlsSecretName)) -}}
{{- fail "gateway.tls.secretName is required when gateway.tls.enabled=true." -}}
{{- end -}}
{{- if and $tlsEnabled $tlsAutoGenerate (empty (trim $tlsHostname)) -}}
{{- fail "gateway.tls.hostname is required when gateway.tls.autoGenerate=true." -}}
{{- end -}}
{{- $service := dig "envoyProxy" "service" (dict) .Values.gateway -}}
{{- $nodePorts := get $service "nodePorts" | default (dict) -}}
{{- if $nodePorts -}}
{{- if ne (get $service "type") "NodePort" -}}
{{- fail "gateway.envoyProxy.service.nodePorts requires service.type=NodePort." -}}
{{- end -}}
{{- if get $service "patch" -}}
{{- fail "gateway.envoyProxy.service.nodePorts and service.patch are mutually exclusive." -}}
{{- end -}}
{{- if and $httpEnabled $tlsEnabled (get $nodePorts "http") (get $nodePorts "https") (eq (int $nodePorts.http) (int $nodePorts.https)) -}}
{{- fail "gateway.envoyProxy.service.nodePorts.http and https must differ when both listeners are enabled." -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- $builtInRedisEnabled := dig "redis" "enabled" true .Values.metadata -}}
{{- $sharedEnablePassword := dig "redis" "enablePassword" false .Values.metadata -}}
{{- $sharedPassword := dig "redis" "password" "" .Values.metadata -}}
{{- $existingSecret := dig "redis" "existingSecret" "" .Values.metadata -}}
{{- if and $existingSecret (or $sharedPassword (dig "service" "redis" "password" "" .Values.metadata) (dig "dependencies" "redis" "password" "" .Values.gatewayPlugin) (dig "dependencies" "redis" "password" "" .Values.gpuOptimizer)) -}}
{{- fail "metadata.redis.existingSecret is mutually exclusive with Redis password values." -}}
{{- end -}}
{{- if and $existingSecret (empty (trim (dig "redis" "existingSecretPasswordKey" "redis-password" .Values.metadata))) -}}
{{- fail "metadata.redis.existingSecretPasswordKey must be non-empty." -}}
{{- end -}}

{{- /* Shared Redis password must be non-empty when enablePassword is true */ -}}
{{- if and $sharedEnablePassword (not $existingSecret) (empty (trim $sharedPassword)) -}}
{{- fail "metadata.redis.enablePassword=true requires a non-empty metadata.redis.password." -}}
{{- end -}}

{{- /* When builtIn Redis is disabled, all components must declare an external Redis host */ -}}
{{- if not $builtInRedisEnabled -}}
{{- $missingHosts := list -}}
{{- if empty (trim (dig "service" "redis" "host" "" .Values.metadata)) -}}
  {{- $missingHosts = append $missingHosts "metadata.service.redis.host" -}}
{{- end -}}
{{- if empty (trim (dig "dependencies" "redis" "host" "" .Values.gatewayPlugin)) -}}
  {{- $missingHosts = append $missingHosts "gatewayPlugin.dependencies.redis.host" -}}
{{- end -}}
{{- if empty (trim (dig "dependencies" "redis" "host" "" .Values.gpuOptimizer)) -}}
  {{- $missingHosts = append $missingHosts "gpuOptimizer.dependencies.redis.host" -}}
{{- end -}}

{{- if gt (len $missingHosts) 0 -}}
{{- fail (printf "metadata.redis.enabled=false requires non-empty values for %s." (join ", " $missingHosts)) -}}
{{- end -}}
{{- end -}}

{{- /*
  Prevent the use of component-specific Redis passwords when the shared builtIn Redis is enabled.
  This OR block checks whether any custom password is set across the three components.
*/ -}}
{{- if and $builtInRedisEnabled (or
  (dig "service" "redis" "password" "" .Values.metadata)
  (dig "dependencies" "redis" "password" "" .Values.gatewayPlugin)
  (dig "dependencies" "redis" "password" "" .Values.gpuOptimizer)) -}}
{{- fail "built-in Redis does not support component-specific passwords; use metadata.redis.enablePassword/password for shared built-in Redis auth or disable built-in Redis for external Redis passwords." -}}
{{- end -}}

{{- if and
  (dig "auth" "bearerToken" "" .Values.gatewayPlugin)
  (hasKey (dig "container" "envs" dict .Values.gatewayPlugin) "AIBRIX_AUTH_BEARER_TOKEN") -}}
{{- fail "gatewayPlugin.auth.bearerToken and gatewayPlugin.container.envs.AIBRIX_AUTH_BEARER_TOKEN are mutually exclusive; configure the gateway API key in only one place." -}}
{{- end -}}

{{- end -}}

{{/*
Redis AUTH and PING using RESP bulk strings so passwords can contain whitespace.
The shell command receives the Redis host and port as $1 and $2.
*/}}
{{- define "aibrix.redis.authWaitCommand" -}}
passwordLength=$(printf %s "$REDIS_PASSWORD" | wc -c)
until printf '*2\r\n$4\r\nAUTH\r\n$%d\r\n%s\r\n*1\r\n$4\r\nPING\r\n' "$passwordLength" "$REDIS_PASSWORD" |
  nc -w 1 "$1" "$2" | grep -q '^+PONG'; do
  echo waiting for redis
  sleep 2
done
{{- end -}}

{{/*
Return whether the shared Redis password config is enabled.
*/}}
{{- define "aibrix.redis.sharedHasPassword" -}}
{{- if or (dig "redis" "enablePassword" false .Values.metadata) (dig "redis" "password" "" .Values.metadata) (dig "redis" "existingSecret" "" .Values.metadata) -}}true{{- end -}}
{{- end -}}

{{/*
Return whether a component Redis connection should use password auth.
Supported components: metadataService, gatewayPlugin, gpuOptimizer.
*/}}
{{- define "aibrix.redis.connectionHasPassword" -}}
{{- $sharedEnabled := dig "redis" "enablePassword" false .Values.metadata -}}
{{- $sharedPassword := dig "redis" "password" "" .Values.metadata -}}

{{- $componentPassword := "" -}}
{{- if eq .component "metadataService" -}}
  {{- $componentPassword = dig "service" "redis" "password" "" .Values.metadata -}}
{{- else if eq .component "gatewayPlugin" -}}
  {{- $componentPassword = dig "dependencies" "redis" "password" "" .Values.gatewayPlugin -}}
{{- else if eq .component "gpuOptimizer" -}}
  {{- $componentPassword = dig "dependencies" "redis" "password" "" .Values.gpuOptimizer -}}
{{- end -}}

{{- if or $sharedEnabled $sharedPassword $componentPassword (dig "redis" "existingSecret" "" .Values.metadata) -}}true{{- end -}}
{{- end -}}

{{/*
Return whether the Redis Secret should be rendered.
*/}}
{{- define "aibrix.redis.anyPasswordsConfigured" -}}
{{- if and (not (dig "redis" "existingSecret" "" .Values.metadata)) (or
  (include "aibrix.redis.sharedHasPassword" .)
  (include "aibrix.redis.connectionHasPassword" (dict "Values" .Values "component" "metadataService"))
  (include "aibrix.redis.connectionHasPassword" (dict "Values" .Values "component" "gatewayPlugin"))
  (include "aibrix.redis.connectionHasPassword" (dict "Values" .Values "component" "gpuOptimizer"))) -}}true{{- end -}}
{{- end -}}

{{/*
Return the Redis password Secret key name for a component.
*/}}
{{- define "aibrix.redis.connectionPasswordKey" -}}
{{- if dig "redis" "existingSecret" "" .Values.metadata -}}
{{- dig "redis" "existingSecretPasswordKey" "redis-password" .Values.metadata -}}
{{- else if eq .component "metadataService" -}}metadata-service-redis-password
{{- else if eq .component "gatewayPlugin" -}}gateway-plugin-redis-password
{{- else if eq .component "gpuOptimizer" -}}gpu-optimizer-redis-password
{{- else if eq .component "redis" -}}redis-password
{{- else -}}
{{- fail (printf "aibrix.redis.connectionPasswordKey: unknown component %q" .component) -}}
{{- end -}}
{{- end -}}

{{- define "aibrix.redis.secretName" -}}
{{- default (printf "%s-redis" (include "aibrix.fullname" .)) (dig "redis" "existingSecret" "" .Values.metadata) -}}
{{- end -}}

{{/* Trigger rollouts when the Secret-backed Redis credentials change. */}}
{{- define "aibrix.redis.authenticationChecksum" -}}
{{- dict "shared" .Values.metadata.redis.password "gateway" .Values.gatewayPlugin.dependencies.redis.password "metadata" .Values.metadata.service.redis.password "optimizer" .Values.gpuOptimizer.dependencies.redis.password "existingSecret" (dig "redis" "existingSecret" "" .Values.metadata) "existingSecretPasswordKey" (dig "redis" "existingSecretPasswordKey" "redis-password" .Values.metadata) | toJson | sha256sum -}}
{{- end -}}
