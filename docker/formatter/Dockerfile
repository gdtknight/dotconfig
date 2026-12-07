FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

# 기본 도구 및 런타임 설치 (Node.js, Python, OpenJDK 17, clang-format, curl, unzip)
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    unzip \
    clang-format \
    openjdk-17-jre-headless \
    nodejs \
    npm \
    python3 \
    python3-pip \
    && rm -rf /var/lib/apt/lists/*

# 1. Prettier (JS, TS, JSON, Markdown, CSS, SCSS)
RUN npm install -g --no-fund --no-audit prettier@3.10.2

# 2. Ruff & Black (Python)
RUN pip install --no-cache-dir --break-system-packages ruff==0.17.6 black==26.12.0

# 3. Google Java Format (Java) + SHA-256 검증
RUN curl -fsSL -o /usr/local/lib/google-java-format.jar \
    https://github.com/google/google-java-format/releases/download/v1.24.0/google-java-format-1.24.0-all-deps.jar && \
    echo "812f805f58112460edf01bf202a8e61d0fd1f35c0d4fabd54220640776ec57a1  /usr/local/lib/google-java-format.jar" | sha256sum -c - && \
    printf '#!/bin/sh\nexec java -jar /usr/local/lib/google-java-format.jar "$@"\n' > /usr/local/bin/google-java-format && \
    chmod +x /usr/local/bin/google-java-format

# 4. StyLua (Lua) - 아키텍처 자동 감지 (arm64 / amd64) + SHA-256 검증
RUN ARCH=$(dpkg --print-architecture) && \
    case "$ARCH" in \
      arm64) \
        STYLUA_ARCH="linux-aarch64"; \
        STYLUA_SHA="ad2f1b2bcb215ca3009310f8978ad14db78057cec1b4767b4f73cc7f3ba8047e"; \
        ;; \
      amd64) \
        STYLUA_ARCH="linux-x86_64"; \
        STYLUA_SHA="ee9f8f9ba7c19079809d017a5d3f265a9575d1313c0fd24562cbabb99ed26f4f"; \
        ;; \
      *) \
        echo "Unsupported architecture: $ARCH" >&2; exit 1; \
        ;; \
    esac && \
    curl -fsSL -o /tmp/stylua.zip "https://github.com/JohnnyMorganz/StyLua/releases/download/v2.0.2/stylua-${STYLUA_ARCH}.zip" && \
    echo "${STYLUA_SHA}  /tmp/stylua.zip" | sha256sum -c - && \
    unzip /tmp/stylua.zip -d /usr/local/bin && \
    rm -f /tmp/stylua.zip && \
    chmod +x /usr/local/bin/stylua

RUN useradd --create-home --uid 10001 --shell /usr/sbin/nologin formatter \
    && mkdir -p /workspace \
    && chown formatter:formatter /workspace

ENV HOME=/tmp
WORKDIR /workspace
USER formatter
