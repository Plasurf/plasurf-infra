FROM python:3.14-slim@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --require-hashes -r requirements.txt \
 && useradd --system --no-create-home app
COPY mapping.json source.py place_name.py bucket.py database.py place_import.py ./
USER app
ENTRYPOINT ["python", "/app/place_import.py"]
