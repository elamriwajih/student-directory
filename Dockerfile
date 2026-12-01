# syntax=docker/dockerfile:1
# Base image is a build argument so it can be pinned/updated in one place.
ARG PYTHON_IMAGE=python:3.12-slim

# ---------- build stage: install dependencies into a virtualenv ----------
FROM ${PYTHON_IMAGE} AS build
ENV PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1
RUN python -m venv /venv
COPY requirements.txt .
RUN /venv/bin/pip install -r requirements.txt \
    && /venv/bin/pip uninstall -y pip   # pip is not needed at runtime (scanner finding)

# ---------- runtime stage ----------
FROM ${PYTHON_IMAGE}
# Upgrade OS packages to pick up security fixes (reduces scanner findings).
RUN apt-get update && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/* \
    && python -m pip uninstall -y pip \
    && groupadd --gid 10001 app \
    && useradd --uid 10001 --gid app --no-create-home --shell /usr/sbin/nologin app \
    && mkdir -p /data && chown app:app /data

ENV PATH="/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    APP_TITLE="Student Directory" \
    DB_PATH=/data/students.db \
    PORT=5000

WORKDIR /app
COPY --from=build /venv /venv
COPY app.py .
COPY templates/ templates/

# Run as an unprivileged user (numeric so Kubernetes runAsNonRoot can verify it).
USER 10001
EXPOSE 5000
VOLUME ["/data"]

HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:5000/healthz', timeout=2)"

# --worker-tmp-dir /tmp lets gunicorn work with a read-only root filesystem
# (Kubernetes mounts a writable emptyDir at /tmp).
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "2", "--worker-tmp-dir", "/tmp", "--access-logfile", "-", "app:app"]
