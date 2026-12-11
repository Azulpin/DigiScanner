#!/usr/bin/env bash
set -euo pipefail

IMAGE="${1:?Debes indicar la imagen Docker a desplegar (ej. ghcr.io/azulpin/digiscanner-web:0.9.5)}"
NAMESPACE="digiscanner"
REPLICAS=2

echo "=== Iniciando despliegue Blue-Green para imagen: ${IMAGE} ==="

ACTIVE_COLOR=$(kubectl get svc digiscanner-active -n "${NAMESPACE}" -o jsonpath='{.spec.selector.version}')

if [ "${ACTIVE_COLOR}" = "blue" ]; then
  TARGET_COLOR="green"
else
  TARGET_COLOR="blue"
fi

echo "Entorno activo actual: ${ACTIVE_COLOR}"
echo "Entorno destino (nuevo): ${TARGET_COLOR}"

rollback() {
  echo "ERROR: Fallo detectado en digiscanner-${TARGET_COLOR}. Ejecutando ROLLBACK automatico..."
  kubectl rollout undo deployment/digiscanner-"${TARGET_COLOR}" -n "${NAMESPACE}" || true
  kubectl scale deployment/digiscanner-"${TARGET_COLOR}" -n "${NAMESPACE}" --replicas=0
  echo "Rollback completado. El trafico de produccion permanece seguro en ${ACTIVE_COLOR}."
  exit 1
}

# 1. Actualizar la imagen y escalar el entorno inactivo
kubectl set image deployment/digiscanner-"${TARGET_COLOR}" digiscanner-web="${IMAGE}" -n "${NAMESPACE}"
kubectl scale deployment/digiscanner-"${TARGET_COLOR}" -n "${NAMESPACE}" --replicas="${REPLICAS}"

# 2. Esperar a que los Pods pasen las Readiness Probes
if ! kubectl rollout status deployment/digiscanner-"${TARGET_COLOR}" -n "${NAMESPACE}" --timeout=120s; then
  rollback
fi

# 3. Smoke test interno contra el endpoint /health del nuevo despliegue
echo "Ejecutando prueba de salud (/health) en digiscanner-${TARGET_COLOR}..."
if ! kubectl run smoke-test-"${TARGET_COLOR}" -n "${NAMESPACE}" \
  --image=curlimages/curl:8.10.1 \
  --rm -i --restart=Never --quiet \
  -- curl -sf --max-time 5 "http://digiscanner-preview.${NAMESPACE}.svc.cluster.local/health" > /dev/null; then
  rollback
fi

# 4. Conmutacion de trafico sin tiempo de inactividad (Zero-Downtime Switch)
echo "Conmutando trafico de produccion hacia ${TARGET_COLOR}..."
kubectl patch svc digiscanner-active -n "${NAMESPACE}" \
  -p "{\"spec\":{\"selector\":{\"app\":\"digiscanner\",\"version\":\"${TARGET_COLOR}\"}}}"

kubectl patch svc digiscanner-preview -n "${NAMESPACE}" \
  -p "{\"spec\":{\"selector\":{\"app\":\"digiscanner\",\"version\":\"${ACTIVE_COLOR}\"}}}"

# 5. Escalar a 0 el entorno antiguo
echo "Reduciendo entorno anterior (${ACTIVE_COLOR}) a 0 replicas..."
kubectl scale deployment/digiscanner-"${ACTIVE_COLOR}" -n "${NAMESPACE}" --replicas=0

echo "=== Despliegue Blue-Green completado con exito. Version activa: ${TARGET_COLOR} ==="