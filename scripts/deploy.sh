#!/usr/bin/env bash
# Deploy the Student Directory to a local Kubernetes cluster (bash).
# Usage: ./scripts/deploy.sh [image]   (default ghcr.io/elamriwajih/student-directory:latest)
set -euo pipefail
IMAGE="${1:-ghcr.io/elamriwajih/student-directory:latest}"
cd "$(dirname "$0")/.."

if ! kubectl get secret ghcr-registry >/dev/null 2>&1; then
  read -rp "GitHub username: " GH_USER
  read -rsp "GitHub token (read:packages): " TOKEN; echo
  kubectl create secret docker-registry ghcr-registry \
    --docker-server=ghcr.io --docker-username="$GH_USER" --docker-password="$TOKEN" >/dev/null
fi

kubectl apply -f k8s/rbac.yaml -f k8s/configmap.yaml -f k8s/secret.yaml -f k8s/pv.yaml -f k8s/pvc.yaml -f k8s/service.yaml
sed "s#ghcr.io/elamriwajih/student-directory:latest#${IMAGE}#g" k8s/deployment.yaml | kubectl apply -f -
kubectl rollout status deployment/student-directory --timeout=180s
kubectl get deployment,pods,svc,pvc -l app=student-directory
echo "Open http://localhost:30080"
