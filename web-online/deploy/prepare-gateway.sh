#!/bin/sh
set -eu
getent group collabora-web >/dev/null || groupadd --system collabora-web
getent passwd collabora-web >/dev/null || useradd --system --gid collabora-web --home-dir /data/collabora-online/data --shell /sbin/nologin collabora-web
chgrp collabora-web /data/collabora-online
chmod 750 /data/collabora-online
install -d -m 700 -o collabora-web -g collabora-web /data/collabora-online/data
if [ ! -f /data/collabora-online/deploy/gateway.env ]; then
    umask 077
    {
        printf '%s\n' 'OFFICE_DATA_DIR=/data/collabora-online/data' 'OFFICE_PUBLIC_ORIGIN=https://oo.gzjtjt.cn' 'OFFICE_DISCOVERY_URL=https://oo.gzjtjt.cn/collabora/hosting/discovery' 'OFFICE_JWT_ISSUER=collabora-isolated-validation' 'OFFICE_ACTIVE_KID=validation-20261119' 'OFFICE_AUTH_MODE=jwt' 'OFFICE_BIND=192.168.0.57' 'OFFICE_PORT=18080' 'OFFICE_SESSION_TTL_SECONDS=3600'
        printf 'OFFICE_ACTIVE_KEY='
        openssl rand -hex 32
    } > /data/collabora-online/deploy/gateway.env
fi
chmod 600 /data/collabora-online/deploy/gateway.env
