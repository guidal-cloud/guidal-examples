# Base image pinned by tag AND digest (linux/amd64 + arm64 index). To bump:
#   docker buildx imagetools inspect python:<new-tag>   # copy the top-level "Digest"
# and replace both FROM lines.

# --- build stage: install dependencies (none yet), verified by hash ---
FROM python:3.12.16-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016 AS build
RUN python -m venv --without-pip /venv
COPY requirements.txt .
RUN if grep -q '^[^#]' requirements.txt; then \
      pip --python /venv/bin/python install --no-cache-dir --disable-pip-version-check \
        --require-hashes --only-binary=:all: -r requirements.txt; \
    fi

# --- runtime stage ---
FROM python:3.12.16-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016
# OS security fixes the base image does not have yet (AGENTS.md section 2, rule 6).
RUN apt-get update && apt-get upgrade -y --no-install-recommends && find /var/lib/apt/lists -mindepth 1 -delete
# No package manager at runtime: remove pip and the ensurepip wheel it could be
# reinstalled from, so the running image has no installer.
RUN python -m pip uninstall --yes --no-cache-dir pip \
    && rm -rf /usr/local/lib/python3.12/ensurepip
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PATH=/venv/bin:$PATH
COPY --from=build /venv /venv
WORKDIR /app
COPY worker.py ./
USER 1000
CMD ["python", "worker.py"]
