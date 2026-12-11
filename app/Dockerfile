# syntax=docker/dockerfile:1

# Stage 1: install dependencies into a virtualenv. Build tools stay in this stage.
FROM python:3.11-slim-bookworm AS build
ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1
RUN python -m venv /venv
COPY requirements.txt /tmp/requirements.txt
RUN /venv/bin/pip install -r /tmp/requirements.txt

# Stage 2: the runtime image. Only the virtualenv and the source are copied in.
FROM python:3.11-slim-bookworm AS runtime
ARG APP_VERSION=1.0.0
ENV PATH=/venv/bin:$PATH \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/srv/src \
    APP_VERSION=${APP_VERSION}

# A fixed, numeric, unprivileged user, so Kubernetes can check runAsNonRoot.
RUN groupadd --system --gid 10001 app \
 && useradd --system --uid 10001 --gid app --no-create-home --shell /usr/sbin/nologin app

COPY --from=build /venv /venv
WORKDIR /srv
COPY src/ ./src/

USER 10001:10001
EXPOSE 8000

# Exec form: uvicorn is PID 1 and gets SIGTERM when Kubernetes stops the pod.
CMD ["uvicorn", "kfsapp.main:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log"]
