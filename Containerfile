FROM quay.io/hummingbird/python:3.14-fips-builder AS lock
USER 0
RUN pip install --no-cache-dir uv==0.13.7
WORKDIR /lock
COPY pyproject.toml uv.lock ./
RUN uv export --frozen --no-dev --no-emit-project \
      --format requirements-txt -o /requirements.txt

# Hummingbird FIPS builder bug: rpm can't verify ML-DSA-87+Ed448 package signatures, so dnf runs on the non-FIPS builder (gpgcheck still on). Revert when fixed.
FROM quay.io/hummingbird/python:3.14-builder AS builder
USER 0
RUN dnf install -y --setopt=install_weak_deps=False systemd && dnf clean all
WORKDIR /app
RUN python3 -m venv /app/venv
ENV PATH="/app/venv/bin:$PATH"
COPY --from=lock /requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --no-deps -r /tmp/requirements.txt
COPY pyproject.toml README.md ./
COPY src/ ./src/
RUN pip install --no-cache-dir --no-deps .
RUN mkdir -p /staging/usr/bin /staging/usr/lib64 && \
    cp /usr/bin/journalctl /staging/usr/bin/ && \
    ldd /usr/bin/journalctl | \
    grep "=> /" | awk '{print $3}' | sort -u | \
    xargs -I{} cp -L {} /staging/usr/lib64/ 2>/dev/null || true && \
    find /usr/lib64/systemd -name 'libsystemd-shared*' -exec cp {} /staging/usr/lib64/ \;

FROM quay.io/hummingbird/python:3.14-fips

LABEL name="mcp-podman-crunchtools" \
      version="1.5.0" \
      summary="MCP server for Podman container management via the Podman REST API" \
      maintainer="crunchtools.com" \
      org.opencontainers.image.source="https://github.com/crunchtools/mcp-podman" \
      org.opencontainers.image.description="MCP server for Podman container management" \
      org.opencontainers.image.licenses="AGPL-3.0-or-later"

COPY --from=builder /app/venv /app/venv
COPY --from=builder /staging/usr/bin/ /usr/bin/
COPY --from=builder /staging/usr/lib64/ /usr/lib64/
ENV PATH="/app/venv/bin:$PATH"

EXPOSE 8023
ENTRYPOINT ["python", "-m", "mcp_podman_crunchtools"]
