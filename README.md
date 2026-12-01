# Student Directory — CS353 Lab 10 mini-project

A small **Python + Flask + SQLite** web app, packaged with **Docker**, built and published by **GitLab CI/CD**, and deployed to **Kubernetes** with a ConfigMap, a Secret, persistent storage (PV/PVC), RBAC and a hardened security context.

```
Browser ──► Service (NodePort 30080) ──► Deployment ──► Pod (Flask / gunicorn, uid 10001)
                                                         ├─ ConfigMap  APP_TITLE, DB_PATH
                                                         ├─ Secret     SECRET_KEY
                                                         └─ PVC ─► PV  /data/students.db
Source ──► GitLab repo ──► CI: test → build → push → scan ──► GitLab Container Registry
```

## Project layout

| Path | What it is |
|---|---|
| `app.py`, `templates/index.html` | The Flask application |
| `requirements.txt`, `requirements-dev.txt` | Runtime and test dependencies (pinned) |
| `tests/` | pytest unit tests (run in the CI `test` stage) |
| `Dockerfile`, `.dockerignore` | Multi-stage image, non-root user, no pip at runtime |
| `.gitlab-ci.yml` | `test → build → push → scan` pipeline (+ manual Kaniko fallback) |
| `k8s/` | `configmap`, `secret`, `pv`, `pvc`, `deployment`, `service`, `rbac` manifests |
| `scripts/deploy.ps1`, `scripts/deploy.sh` | One-command deploy to Docker Desktop Kubernetes |
| `evidence/` | Captured command outputs and Trivy scan reports |
| `docs/` | Report (PDF + editable HTML) and screenshots |

## Configuration

| Variable | Source in Kubernetes | Default |
|---|---|---|
| `APP_TITLE` | ConfigMap `student-directory-config` | `Student Directory` |
| `DB_PATH` | ConfigMap `student-directory-config` | `/data/students.db` |
| `SECRET_KEY` | Secret `student-directory-secret` (signs the session cookie) | dev-only fallback |

## Part A — run and test locally

```bash
python -m venv .venv && . .venv/bin/activate        # Windows: .venv\Scripts\activate
pip install -r requirements-dev.txt
pytest -v                                           # 5 tests
DB_PATH=./students.db APP_TITLE="Student Directory" python app.py   # http://localhost:5000
```
PowerShell: `$env:DB_PATH=".\students.db"; python app.py`

## Part B — Docker

```bash
docker build -t student-directory:1.1 .
docker volume create student-data
docker run -d --name student-directory -p 8080:5000 \
  -e APP_TITLE="Student Directory (Docker)" -v student-data:/data student-directory:1.1
# open http://localhost:8080 and add a student
```

## Part C — GitLab repository and pipeline

```bash
git remote add origin https://gitlab.com/<namespace>/student-directory.git
git push -u origin main
```
The pipeline runs automatically:

| Stage | Job | What it does |
|---|---|---|
| test | `unit-tests` | installs deps, runs pytest, publishes a JUnit report |
| build | `build-image` | `docker build` (Docker-in-Docker), saves the image as an artifact |
| push | `push-image` | logs in with `$CI_REGISTRY_USER`/`$CI_REGISTRY_PASSWORD`, pushes `:<sha>` and `:latest` |
| scan | `trivy-scan` | scans the pushed image, keeps `trivy-report.txt` as an artifact |
| push (manual) | `build-push-kaniko` | **fallback** if the Runner does not allow privileged Docker-in-Docker |

The image ends up at **Deploy → Container Registry** as `registry.gitlab.com/<namespace>/student-directory`.

**F1 — CI/CD variables.** The pipeline only uses GitLab's predefined, job-scoped registry credentials, so nothing secret is in the repo. If you add your own (for example a `KUBE_TOKEN` or a Docker Hub password) create it under **Settings → CI/CD → Variables** with **Masked** and **Protected** ticked and reference it as `$NAME`.

## Part D/E — Kubernetes (Docker Desktop)

1. Create a GitLab **Deploy Token** (Settings → Repository → Deploy tokens, scope `read_registry`).
2. Deploy (the script asks for the token and never writes it to disk):

```powershell
.\scripts\deploy.ps1 -Image registry.gitlab.com/<namespace>/student-directory:latest
```
or manually:
```bash
kubectl create secret docker-registry gitlab-registry --docker-server=registry.gitlab.com \
  --docker-username=<deploy-token-user> --docker-password=<deploy-token>
# edit the image: line in k8s/deployment.yaml (2 places), then:
kubectl apply -f k8s/
kubectl rollout status deployment/student-directory
```
Open **http://localhost:30080** (or `kubectl port-forward svc/student-directory 8080:80`).

Checks:
```bash
kubectl get deployment,pods,svc -l app=student-directory
kubectl get configmap student-directory-config
kubectl describe secret student-directory-secret      # shows size only, never the value
kubectl get pv,pvc                                    # STATUS must be Bound
```
Persistence test: add a student → `kubectl delete pod -l app=student-directory` → wait for the new Pod → the student is still listed.

Change the title: `kubectl edit configmap student-directory-config` then `kubectl rollout restart deployment/student-directory`.

> One replica only: SQLite on a shared volume is not safe for several writers. `strategy: Recreate` makes the old Pod release the volume first. hostPath is fine for a single-node classroom cluster, not for production.

## Part F — Security

* **F2 Scan:** `trivy image registry.gitlab.com/<namespace>/student-directory:latest` (also runs in CI). Reports are in `evidence/scan/`.
* **F3 RBAC:** `k8s/rbac.yaml` creates a read-only Role (get/list/watch on pods, services, configmaps, PVCs, deployments; **no secrets**) bound to the `student-viewer` ServiceAccount/User. Test:
  ```bash
  kubectl auth can-i list pods   --as=system:serviceaccount:default:student-viewer   # yes
  kubectl auth can-i delete pods --as=system:serviceaccount:default:student-viewer   # no
  kubectl get secrets --as=student-viewer                                            # Forbidden
  ```
  The app itself runs as `student-directory-app` with no permissions and no mounted token.
* **F4 Security context:** `runAsNonRoot`, uid/gid 10001, `readOnlyRootFilesystem`, `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, `seccompProfile: RuntimeDefault`. Writable paths are only `/data` (PVC) and `/tmp` (emptyDir). A tiny init container (only `CHOWN`/`FOWNER` capabilities) fixes ownership of the hostPath folder, because hostPath ignores `fsGroup`.
* **F5 Secrets:** `k8s/secret.yaml` holds a **dummy** value. Base64 is not encryption. For anything real use `kubectl create secret generic student-directory-secret --from-literal=SECRET_KEY=...` and keep it out of Git.

## Part H — backup and restore (PowerShell)

```powershell
$POD = kubectl get pods -l app=student-directory -o jsonpath="{.items[0].metadata.name}"
kubectl exec $POD -- python -c "import sqlite3; src=sqlite3.connect('/data/students.db'); dst=sqlite3.connect('/tmp/students-backup.db'); src.backup(dst); dst.close(); src.close()"
kubectl cp "${POD}:/tmp/students-backup.db" ".\students-backup.db"
kubectl exec $POD -- rm /data/students.db          # simulate data loss -> list is empty
kubectl cp ".\students-backup.db" "${POD}:/data/students.db"   # restore -> records are back
```
The app recreates its table on every connection, so it keeps answering (with an empty list) between the delete and the restore. The `kubectl.kubernetes.io/default-container` annotation makes `exec`/`cp` target the app container, not the init container.

## Clean up

```bash
kubectl delete -f k8s/ && kubectl delete secret gitlab-registry
docker rm -f student-directory && docker volume rm student-data
```
