#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
VALUES_FILE="${ROOT_DIR}/values.env"

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl is required on PATH" >&2
  exit 1
fi

kubectl config current-context >/dev/null 2>&1 || {
  echo "No active kubectl context. Configure kubectl before running restart." >&2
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

kubectl -n "${NAMESPACE}" rollout restart deployment/web
kubectl -n "${NAMESPACE}" rollout restart deployment/db

echo "Restart triggered. Monitor with: kubectl -n ${NAMESPACE} rollout status deployment/web"
echo "and: kubectl -n ${NAMESPACE} rollout status deployment/db"
