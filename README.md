# Student Directory — CS353 Lab 10 mini-project

A small **Python + Flask + SQLite** web app, packaged with **Docker**, built and published by **GitHub Actions**, and deployed to **Kubernetes** with a ConfigMap, a Secret, persistent storage (PV/PVC), RBAC and a hardened security context.

```
Browser ──► Service (NodePort 30080) ──► Deployment ──► Pod (Flask / gunicorn, uid 10001)
                                                         ├─ ConfigMap  APP_TITLE, DB_PATH
                                                         ├─ Secret     SECRET_KEY
                                                         └─ PVC ─► PV  /data/students.db
Source ──► GitHub repo ──► Actions: test → build → push → scan ──► GitHub Container Registry (ghcr.io)
```

## Project layout

| Path | What it is |
|---|---|
| `app.py`, `templates/index.html` | The Flask application |
| `requirements.txt`, `requirements-dev.txt` | Runtime and test dependencies (pinned) |
| `tests/` | pytest unit tests (run in the CI `test` stage) |
| `Dockerfile`, `.dockerignore` | Multi-stage image, non-root user, no pip at runtime |
| `.github/workflows/ci.yml` | GitHub Actions pipeline: `test → build → push → scan` |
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

## Part C — GitHub repository and pipeline

Repository: **https://github.com/elamriwajih/student-directory** (private).

The pipeline (`.github/workflows/ci.yml`) runs on every push to `main`:

| Job / step | What it does |
|---|---|
| `test` | installs deps and runs pytest |
| `build-push` → Build | `docker build` tagged with the commit SHA and `latest` |
| `build-push` → Push | logs in to `ghcr.io` with the built-in `GITHUB_TOKEN`, pushes both tags |
| `build-push` → Trivy | scans the pushed image, uploads `trivy-report` as an artifact |

The image appears under the repository's **Packages** as `ghcr.io/elamriwajih/student-directory`.

**F1 — Secrets in CI.** The workflow uses only the automatic `GITHUB_TOKEN` (valid for one run, limited by `permissions: packages: write`), so no credential is in the repository. Any extra credential goes in **Settings → Secrets and variables → Actions** and is used as `${{ secrets.NAME }}`; GitHub masks it in logs.

## Part D/E — Kubernetes (Docker Desktop)

1. Create a GitHub **Personal Access Token (classic)** with only `read:packages` (Settings → Developer settings → Personal access tokens).
2. Deploy (the script asks for the token and never writes it to disk):

```powershell
.\scripts\deploy.ps1
```
or manually:
```bash
kubectl create secret docker-registry ghcr-registry --docker-server=ghcr.io \
  --docker-username=<github-user> --docker-password=<token>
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

* **F2 Scan:** `trivy image ghcr.io/elamriwajih/student-directory:latest` (also runs in CI). Reports are in `evidence/scan/`.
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
kubectl delete -f k8s/ && kubectl delete secret ghcr-registry
docker rm -f student-directory && docker volume rm student-data
```
