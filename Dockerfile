# Stage 1: download and extract the binary
FROM ubuntu:24.04 AS builder

ARG JUJU_VERSION=3.6.8
ARG JUJU_ARCH=amd64
ARG JUJU_URL="https://launchpad.net/juju/3.6/${JUJU_VERSION}/+download/juju-${JUJU_VERSION}-k8s-${JUJU_ARCH}.tar.xz"

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        curl \
        xz-utils \
        ca-certificates && \
    curl -fsSL "${JUJU_URL}" -o /tmp/juju.tar.xz && \
    tar -xf /tmp/juju.tar.xz -C /tmp/ && \
    chmod +x /tmp/juju && \
    rm -rf /var/lib/apt/lists/*

# Stage 2: minimal runtime image — no curl, no xz-utils, no package manager cache
FROM ubuntu:24.04

COPY --from=builder /tmp/juju /usr/local/bin/juju

RUN apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates && \
    rm -rf /var/lib/apt/lists/*

ENTRYPOINT ["/usr/local/bin/juju"]
