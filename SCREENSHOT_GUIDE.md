# PowerShell screenshot guide (Windows + Docker Desktop)

Before you start: Docker Desktop running, Kubernetes enabled (Settings > Kubernetes > Enable Kubernetes).
Take one screenshot after each numbered block (Win+Shift+S). File names in brackets match the report sections.

## Part A - app and tests  [A1]
```powershell
Expand-Archive .\student-directory.zip -DestinationPath . -Force
cd .\student-directory
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements-dev.txt
pytest -v
```
Screenshot: "5 passed".  (If Activate.ps1 is blocked: `Set-ExecutionPolicy -Scope Process Bypass`)

## Part B - Docker  [B1, B2, B3]
```powershell
docker build -t student-directory:1.1 .
```
B1: end of the build ("naming to ... student-directory:1.1").
```powershell
docker images student-directory
docker run -d --name student-directory -p 8080:5000 -e APP_TITLE="Student Directory (Docker)" -v student-data:/data student-directory:1.1
docker ps --filter name=student-directory
docker exec student-directory id
```
B2: container Up, port 0.0.0.0:8080->5000, uid=10001.
B3: browser at http://localhost:8080 after adding a student.

## Part D/E - Kubernetes (local image, nothing pushed)  [D1..D4]
```powershell
kubectl apply -f k8s/rbac.yaml -f k8s/configmap.yaml -f k8s/secret.yaml -f k8s/pv.yaml -f k8s/pvc.yaml -f k8s/service.yaml
(Get-Content k8s/deployment.yaml -Raw).Replace("ghcr.io/elamriwajih/student-directory:latest","student-directory:1.1").Replace("imagePullPolicy: Always","imagePullPolicy: Never") | kubectl apply -f -
kubectl rollout status deployment/student-directory
kubectl get deployment,pods,svc -l app=student-directory
```
D1: Deployment 1/1, Pod Running, Service 80:30080.
```powershell
kubectl get configmap student-directory-config -o jsonpath="{.data}"
kubectl describe secret student-directory-secret
kubectl get pv,pvc
```
D2: ConfigMap data, Secret shows "SECRET_KEY: 32 bytes" (no value), PV/PVC Bound.
D3: browser at http://localhost:30080, add 2 students.

Persistence  [D4]
```powershell
kubectl get pods -l app=student-directory
kubectl delete pod -l app=student-directory
kubectl wait --for=condition=Ready pod -l app=student-directory --timeout=120s
kubectl get pods -l app=student-directory
```
D4: old and new Pod names; then refresh the browser and screenshot the same students (new pod name at top).

## Part F - Security  [F1..F3]
```powershell
kubectl get pod -l app=student-directory -o jsonpath="{.items[0].spec.securityContext}"; ""
kubectl get pod -l app=student-directory -o jsonpath="{.items[0].spec.containers[0].securityContext}"; ""
kubectl exec deploy/student-directory -- id
kubectl exec deploy/student-directory -- touch /app/hacked
```
F1: runAsNonRoot, readOnlyRootFilesystem, drop ALL, uid=10001, "Read-only file system".
```powershell
kubectl auth can-i get pods    --as=system:serviceaccount:default:student-viewer
kubectl auth can-i delete pods --as=system:serviceaccount:default:student-viewer
kubectl auth can-i get secrets --as=system:serviceaccount:default:student-viewer
kubectl get pods --as=student-viewer
kubectl delete pod -l app=student-directory --as=student-viewer
```
F2: yes / no / no, list works, delete Forbidden.
```powershell
docker run --rm -v //var/run/docker.sock:/var/run/docker.sock aquasec/trivy:0.58.1 image --severity HIGH,CRITICAL student-directory:1.1
```
F3: the Total line (counts per severity) and part of the table.

## Part H - Backup and restore  [H1..H3]
```powershell
$POD = kubectl get pods -l app=student-directory -o jsonpath="{.items[0].metadata.name}"
$POD
kubectl exec $POD -- python -c "import sqlite3; src=sqlite3.connect('/data/students.db'); dst=sqlite3.connect('/tmp/students-backup.db'); src.backup(dst); dst.close(); src.close()"
kubectl cp "${POD}:/tmp/students-backup.db" ".\students-backup.db"
dir .\students-backup.db
```
H1: backup file in your folder.
```powershell
kubectl exec $POD -- rm /data/students.db
```
H2: browser refresh shows "No students yet".
```powershell
kubectl cp ".\students-backup.db" "${POD}:/data/students.db"
```
H3: browser refresh shows the students again.

## Clean up
```powershell
kubectl delete -f k8s/
docker rm -f student-directory
```
