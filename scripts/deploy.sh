#!/usr/bin/env bash
# Deploy the Student Directory to a local Kubernetes cluster (bash).
# Usage: ./scripts/deploy.sh registry.gitlab.com/<namespace>/student-directory:latest
set -euo pipefail
IMAGE="${1:?usage: $0 <image>}"
cd "$(dirname "$0")/.."

if ! kubectl get secret gitlab-registry >/dev/null 2>&1; then
  read -rp "GitLab deploy token username: " TOKEN_USER
  read -rsp "GitLab deploy token: " TOKEN; echo
  kubectl create secret docker-registry gitlab-registry \
    --docker-server=registry.gitlab.com --docker-username="$TOKEN_USER" --docker-password="$TOKEN" >/dev/null
fi

kubectl apply -f k8s/rbac.yaml -f k8s/configmap.yaml -f k8s/secret.yaml -f k8s/pv.yaml -f k8s/pvc.yaml -f k8s/service.yaml
sed "s#registry.gitlab.com/YOUR_NAMESPACE/student-directory:latest#${IMAGE}#g" k8s/deployment.yaml | kubectl apply -f -
kubectl rollout status deployment/student-directory --timeout=180s
kubectl get deployment,pods,svc,pvc -l app=student-directory
echo "Open http://localhost:30080"
