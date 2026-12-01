# See the app running on your Windows PC (nothing pushed)

Requirements: Docker Desktop running. For step B, enable Kubernetes in Docker Desktop (Settings > Kubernetes > Enable).
Open PowerShell in the `student-directory` folder.

## A. Docker only (2 commands)
```powershell
docker build -t student-directory:local .
docker run -d --name sd-demo -p 8080:5000 -e APP_TITLE="Student Directory" -v sd-data:/data student-directory:local
```
Open http://localhost:8080, add a student. Stop it later with `docker rm -f sd-demo`.

## B. Full Kubernetes version (ConfigMap, Secret, PVC, RBAC)
Docker Desktop's Kubernetes can use images you built locally, so nothing is pushed anywhere:
```powershell
docker build -t student-directory:local .
kubectl apply -f k8s/rbac.yaml -f k8s/configmap.yaml -f k8s/secret.yaml -f k8s/pv.yaml -f k8s/pvc.yaml -f k8s/service.yaml
(Get-Content k8s/deployment.yaml -Raw).Replace("ghcr.io/elamriwajih/student-directory:latest","student-directory:local").Replace("imagePullPolicy: Always","imagePullPolicy: Never") | kubectl apply -f -
kubectl rollout status deployment/student-directory
```
Open http://localhost:30080. Persistence test: add a student, run `kubectl delete pod -l app=student-directory`, refresh after a few seconds: the student is still there.
(A "ghcr-registry secret not found" warning is harmless here because nothing is pulled.)

Clean up: `kubectl delete -f k8s/`
