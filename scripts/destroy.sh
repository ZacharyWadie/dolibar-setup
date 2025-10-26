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
  echo "No active kubectl context. Configure kubectl before running destroy." >&2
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

echo "This will delete namespace '${NAMESPACE}' and all contained resources."
read -r -p "Continue? [y/N] " confirm
case "${confirm}" in
  [yY])
    ;;
  *)
    echo "Aborted."
    exit 0
    ;;
esac

if kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1; then
  kubectl delete namespace "${NAMESPACE}"
  echo "Deletion requested. Use 'kubectl get ns ${NAMESPACE}' to watch status."
else
  echo "Namespace ${NAMESPACE} does not exist. Nothing to delete."
fi
