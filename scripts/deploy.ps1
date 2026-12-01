# Deploy the Student Directory to Docker Desktop Kubernetes (PowerShell).
# Usage:  .\scripts\deploy.ps1 -Image registry.gitlab.com/<namespace>/student-directory:latest
param(
  [Parameter(Mandatory = $true)][string]$Image
)
$ErrorActionPreference = "Stop"

# 1) Registry pull secret. Use a GitLab Deploy Token with read_registry scope.
#    The values are read interactively so they never appear in history or Git.
$exists = kubectl get secret gitlab-registry --ignore-not-found -o name
if (-not $exists) {
  $user  = Read-Host "GitLab deploy token username"
  $token = Read-Host "GitLab deploy token" -AsSecureString
  $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($token))
  kubectl create secret docker-registry gitlab-registry `
    --docker-server=registry.gitlab.com --docker-username=$user --docker-password=$plain | Out-Null
  Remove-Variable plain
}

# 2) Apply manifests with the real image name substituted.
kubectl apply -f k8s/rbac.yaml -f k8s/configmap.yaml -f k8s/secret.yaml -f k8s/pv.yaml -f k8s/pvc.yaml -f k8s/service.yaml
(Get-Content k8s/deployment.yaml -Raw).Replace("registry.gitlab.com/YOUR_NAMESPACE/student-directory:latest", $Image) | kubectl apply -f -
kubectl rollout status deployment/student-directory --timeout=180s
kubectl get deployment,pods,svc,pvc -l app=student-directory
Write-Host "Open http://localhost:30080"
