# Deploy the Student Directory to Docker Desktop Kubernetes (PowerShell).
# Usage:  .\scripts\deploy.ps1            (uses ghcr.io/elamriwajih/student-directory:latest)
param(
  [string]$Image = "ghcr.io/elamriwajih/student-directory:latest"
)
$ErrorActionPreference = "Stop"

# 1) Registry pull secret, so Kubernetes can download the private image from GHCR.
#    Use a GitHub Personal Access Token (classic) with only the read:packages scope.
#    The token is typed here and stored only inside the cluster, never in a file.
$exists = kubectl get secret ghcr-registry --ignore-not-found -o name
if (-not $exists) {
  $user  = Read-Host "GitHub username"
  $token = Read-Host "GitHub token (read:packages)" -AsSecureString
  $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($token))
  kubectl create secret docker-registry ghcr-registry `
    --docker-server=ghcr.io --docker-username=$user --docker-password=$plain | Out-Null
  Remove-Variable plain
}

# 2) Apply all manifests (the image name can be overridden with -Image).
kubectl apply -f k8s/rbac.yaml -f k8s/configmap.yaml -f k8s/secret.yaml -f k8s/pv.yaml -f k8s/pvc.yaml -f k8s/service.yaml
(Get-Content k8s/deployment.yaml -Raw).Replace("ghcr.io/elamriwajih/student-directory:latest", $Image) | kubectl apply -f -
kubectl rollout status deployment/student-directory --timeout=180s
kubectl get deployment,pods,svc,pvc -l app=student-directory
Write-Host "Open http://localhost:30080"
