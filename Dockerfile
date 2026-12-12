# syntax=docker/dockerfile:1
#
# Multi-arch (linux/amd64 + linux/arm64) build WITHOUT emulation (no QEMU).
# Everything that needs a RUN happens in the `prep` stage, which always runs on the
# build host's own platform ($BUILDPLATFORM). pip downloads wheels for the target
# platform (--platform), so nothing is executed for the target architecture.
# The final stage only COPYs files and sets metadata - it has no RUN instruction.

FROM --platform=$BUILDPLATFORM python:3.12-alpine AS prep

# set by buildx: amd64 | arm64
ARG TARGETARCH

# Python dependencies for the target architecture (pymdown-extensions pulls PyYAML,
# which ships compiled wheels - hence --platform and --only-binary).
RUN case "$TARGETARCH" in \
      amd64) ARCH=x86_64 ;; \
      arm64) ARCH=aarch64 ;; \
      *) echo "unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac \
 && pip install --no-cache-dir --no-compile --target /deps \
      --platform "musllinux_1_2_${ARCH}" \
      --python-version 3.12 \
      --implementation cp \
      --only-binary=:all: \
      markdown==3.7 \
      pymdown-extensions==10.12 \
      pygments==2.18.0 \
      defusedxml==0.7.1 \
      pyyaml==6.0.4

WORKDIR /app

# JetBrains Mono (OFL) — bundled, the page has no external dependencies.
# --checksum: the build fails if a file at the source changes (supply chain protection).
ARG JBM=https://raw.githubusercontent.com/JetBrains/JetBrainsMono/v2.304/fonts/webfonts
ADD --chmod=644 --checksum=sha256:a9cb1cd82332b23a47e3a1239d25d13c86d16c4220695e34b243effa999f45f2 ${JBM}/JetBrainsMono-Regular.woff2 /app/static/fonts/
ADD --chmod=644 --checksum=sha256:c503cc5ec5f8b2c7666b7ecda1adf44bd45f2e6579b2eba0fc292150416588a2 ${JBM}/JetBrainsMono-Bold.woff2 /app/static/fonts/
ADD --chmod=644 --checksum=sha256:cb6a1b246318ed3885d7dffa14a2609297fe80e9b8e500bea33b52fa312a36a4 ${JBM}/JetBrainsMono-Italic.woff2 /app/static/fonts/
ADD --chmod=644 --checksum=sha256:3a013466c0eee979fb9d42c2d7a8887cd3645dc8b897cfc5b71781cf982efc5a ${JBM}/JetBrainsMono-BoldItalic.woff2 /app/static/fonts/

COPY app/ /app/

# code and dependencies are read-only
RUN chmod -R a+rX,go-w /app /deps


FROM python:3.12-alpine

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/deps

WORKDIR /app

COPY --from=prep /deps /deps
COPY --from=prep /app /app

# unprivileged user (compose overrides it with the UID from .env anyway)
USER 10001:10001

EXPOSE 8080
HEALTHCHECK --interval=60s --timeout=3s CMD wget -qO- http://127.0.0.1:8080/healthz >/dev/null || exit 1

# git revision of the build (set by the deploy workflow; used to skip unchanged builds)
ARG REVISION=dev
LABEL org.opencontainers.image.revision=$REVISION

CMD ["python", "/app/server.py"]
