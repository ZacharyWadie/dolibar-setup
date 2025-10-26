#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
VALUES_FILE="${ROOT_DIR}/values.env"
K8S_DIR="${ROOT_DIR}/k8s"

to_lower() {
  tr '[:upper:]' '[:lower:]'
}

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl is required on PATH" >&2
  exit 1
fi

kubectl config current-context >/dev/null 2>&1 || {
  echo "No active kubectl context. Configure kubectl before deploying." >&2
  exit 1
}

if [ ! -f "${VALUES_FILE}" ]; then
  echo "values.env not found at ${VALUES_FILE}" >&2
  exit 1
fi

set -a
# shellcheck disable=SC1090
. "${VALUES_FILE}"
set +a

: "${NAMESPACE:?Missing NAMESPACE}"
: "${DOMAIN:?Missing DOMAIN}"
: "${INGRESS_CLASS:?Missing INGRESS_CLASS}"
: "${STORAGE_CLASS:?Missing STORAGE_CLASS}"
: "${TZ:?Missing TZ}"

USE_WEB_PVC="$(printf '%s' "${USE_WEB_PVC:-false}" | to_lower)"
TLS_ENABLED="$(printf '%s' "${TLS_ENABLED:-false}" | to_lower)"
INGRESS_ENABLED="$(printf '%s' "${INGRESS_ENABLED:-false}" | to_lower)"

WEB_PVC_NAME="${WEB_PVC_NAME:-web-data}"
export WEB_PVC_NAME

if [ "${USE_WEB_PVC}" = "true" ]; then
  printf -v WEB_VOLUME_SOURCE 'persistentVolumeClaim:\n            claimName: %s' "${WEB_PVC_NAME}"
else
  WEB_VOLUME_SOURCE='emptyDir: {}'
fi
export WEB_VOLUME_SOURCE

if [ "${TLS_ENABLED}" = "true" ]; then
  : "${CLUSTER_ISSUER:?Missing CLUSTER_ISSUER for TLS}"
  TLS_SECRET_NAME="${TLS_SECRET_NAME:-$(echo "${DOMAIN}" | tr '.' '-')-tls}"
  printf -v INGRESS_TLS_SECTION '  tls:\n    - hosts:\n        - %s\n      secretName: %s' "${DOMAIN}" "${TLS_SECRET_NAME}"
  printf -v CERT_LINE '    cert-manager.io/cluster-issuer: %s' "${CLUSTER_ISSUER}"
else
  TLS_SECRET_NAME=""
  INGRESS_TLS_SECTION=""
  CERT_LINE=""
fi
export TLS_SECRET_NAME
export INGRESS_TLS_SECTION

printf -v INGRESS_ANNOTATIONS '    kubernetes.io/ingress.class: %s' "${INGRESS_CLASS}"
if [ -n "${CERT_LINE}" ]; then
  INGRESS_ANNOTATIONS+=$'\n'
  INGRESS_ANNOTATIONS+="${CERT_LINE}"
fi
export INGRESS_ANNOTATIONS

if ! kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1; then
  echo "Creating namespace ${NAMESPACE}"
  envsubst < "${K8S_DIR}/00-namespace.yaml" | kubectl apply -f -
else
  echo "Namespace ${NAMESPACE} already exists"
  envsubst < "${K8S_DIR}/00-namespace.yaml" | kubectl apply -f -
fi

apply_manifest() {
  local file="$1"
  echo "Applying ${file}"
  envsubst < "${file}" | kubectl apply -f -
}

apply_manifest "${K8S_DIR}/10-configmap-apache.yaml"
apply_manifest "${K8S_DIR}/11-configmap-phpini.yaml"
apply_manifest "${K8S_DIR}/20-secret-db.yaml"

if [ "${USE_WEB_PVC}" = "true" ]; then
  apply_manifest "${K8S_DIR}/30-pvc-web.yaml"
fi

apply_manifest "${K8S_DIR}/31-pvc-db.yaml"
apply_manifest "${K8S_DIR}/40-deploy-web.yaml"
apply_manifest "${K8S_DIR}/41-svc-web.yaml"
apply_manifest "${K8S_DIR}/50-deploy-db.yaml"
apply_manifest "${K8S_DIR}/51-svc-db.yaml"

if [ "${INGRESS_ENABLED}" = "true" ]; then
  apply_manifest "${K8S_DIR}/60-ingress.yaml"
fi

kubectl -n "${NAMESPACE}" rollout status deployment/web
kubectl -n "${NAMESPACE}" rollout status deployment/db

cat <<MSG
Deployment complete in namespace ${NAMESPACE}.
Next steps:
  kubectl -n ${NAMESPACE} get all
  kubectl -n ${NAMESPACE} logs deployment/web
  kubectl -n ${NAMESPACE} logs deployment/db
MSG
