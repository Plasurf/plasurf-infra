FROM python:3.14-slim@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --require-hashes -r requirements.txt \
 && useradd --system --no-create-home app
COPY common.py audit.py expire.py media.py metrics.py purge.py sgis.py telemetry.py worker.py ./
USER app
ENTRYPOINT ["python", "/app/worker.py"]
