# Build the user page alongside Admin V2; neither runtime bundle needs Node.js.
FROM --platform=$BUILDPLATFORM node:20-bookworm-slim AS user-ui
WORKDIR /panel/socksdeckpanel/user_front
COPY services/panel/src/socksdeckpanel/user_front/package.json services/panel/src/socksdeckpanel/user_front/package-lock.json ./
RUN npm ci --no-audit --no-fund --loglevel=error --maxsockets=2
COPY services/panel/src/socksdeckpanel/user_front/ ./
RUN SOCKSDECK_USER_FRONT_HEAP_MB=1024 bash scripts/build.sh

# --- Admin V2 UI -------------------------------------------------------------
# Built in a throwaway stage: only its output reaches the final image, which has
# no Node.js. The output is plain JS/CSS, so build it on the build machine's own
# platform even for arm64 images (no QEMU emulation).
FROM --platform=$BUILDPLATFORM node:20-bookworm-slim AS panel-ui
WORKDIR /panel/socksdeckpanel/admin_v2
COPY services/panel/src/socksdeckpanel/admin_v2/package.json services/panel/src/socksdeckpanel/admin_v2/package-lock.json ./
RUN npm ci --no-audit --no-fund --loglevel=error
COPY services/panel/src/socksdeckpanel/admin_v2/ ./
COPY services/panel/src/socksdeckpanel/translations.i18n/ /panel/socksdeckpanel/translations.i18n/
# vite writes to ../static/admin-v2 (/panel/socksdeckpanel/static/admin-v2)
RUN npm run build

# --- SocksDeck Manager ------------------------------------------------------------
FROM ubuntu:24.04
EXPOSE 80
EXPOSE 443

ENV TERM=xterm
ENV TZ=Etc/UTC
ENV DEBIAN_FRONTEND=noninteractive
ENV SOCKSDECK_DISABLE_UPDATE=true
ENV DOCKER_MODE=true
USER root
WORKDIR /opt/socksdeck-manager/

COPY . .
COPY --from=panel-ui /panel/socksdeckpanel/static/admin-v2/ ./services/panel/src/socksdeckpanel/static/admin-v2/
COPY --from=user-ui /panel/socksdeckpanel/static/user-front/ ./services/panel/src/socksdeckpanel/static/user-front/
RUN test -f services/panel/src/socksdeckpanel/static/user-front/manifest.json || \
    test -f services/panel/src/socksdeckpanel/static/user-front/.vite/manifest.json

# python-systemctl must be a real file in /usr/bin (a relative symlink from

RUN mkdir -p /etc/sudoers.d/ && \
    apt-get update && apt-get install -y --no-install-recommends python3 ca-certificates && \
    mkdir -p /opt/socksdeck-manager/data && \
    bash ./scripts/common/socksdeck_installer.sh docker --no-gui --no-log && \
    rm -rf /var/cache/apt/archives /var/lib/apt/lists/* && \
    echo "Defaults:socksdeck-panel !requiretty" >/etc/sudoers.d/socksdeck && \
    echo "socksdeck-panel ALL=(root) NOPASSWD: /opt/socksdeck-manager/scripts/common/commander.py" >>/etc/sudoers.d/socksdeck && \
    chmod 440 /etc/sudoers.d/socksdeck



ENTRYPOINT ["./scripts/docker-init.sh"]
