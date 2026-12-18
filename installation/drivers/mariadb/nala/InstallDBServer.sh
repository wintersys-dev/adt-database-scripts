#!/bin/sh
set -eu

HOME="$(cat /home/homedir.dat 2>/dev/null)"
NALA_WRAPPER="${HOME}/installation/nala_wrapper.sh"

MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"
CLIENT_ONLY=0
BYPASS_CACHE=0
CONFIG_FILE="/etc/mysql/mariadb.conf.d/99-provisioning.cnf"

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)      MARIADB_VERSION="$2"; shift 2 ;;
        --port)         MARIADB_PORT="$2"; shift 2 ;;
        --bind-address) BIND_ADDRESS="$2"; shift 2 ;;
        --client-only)  CLIENT_ONLY=1; shift ;;
        --bypass-cache) BYPASS_CACHE=1; shift ;;
        -h|--help)
            echo "Usage: $0 [--version VERSION] [--port PORT] [--bind-address ADDRESS] [--client-only] [--bypass-cache]"
            exit 0
            ;;
        *)
            echo "ERROR: Unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

# 1. Configure official MariaDB repository if --version is specified
if [ -n "${MARIADB_VERSION}" ]; then
    MAJOR_MINOR="$(printf '%s' "${MARIADB_VERSION}" | cut -d. -f1,2)"
    wget -qO - https://mariadb.com | /bin/sh -s -- --mariadb-server-version="mariadb-${MAJOR_MINOR}" </dev/null
    DEBIAN_FRONTEND=noninteractive nala update </dev/null
fi

# 2. Resolve target packages and machine cache role
if [ "${CLIENT_ONLY}" -eq 1 ]; then
    LOOKUP_PKG="mariadb-client"
    MACHINE_ROLE="webserver"
else
    LOOKUP_PKG="mariadb-server"
    MACHINE_ROLE="database"
fi

# 3. Try exact version first; fall back to major.minor series (e.g. 11.8.10 -> 11.8)
if [ -n "${MARIADB_VERSION}" ]; then
    PKG_VER="$(apt-cache madison "${LOOKUP_PKG}" | awk -F'|' -v v="${MARIADB_VERSION}" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
    if [ -z "${PKG_VER}" ]; then
        MAJOR_MINOR="$(printf '%s' "${MARIADB_VERSION}" | cut -d. -f1,2)"
        echo "Exact version ${MARIADB_VERSION} not found; falling back to ${MAJOR_MINOR} series..."
        PKG_VER="$(apt-cache madison "${LOOKUP_PKG}" | awk -F'|' -v v="${MAJOR_MINOR}" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
    fi
    [ -n "${PKG_VER}" ] || { echo "ERROR: Neither ${MARIADB_VERSION} nor ${MAJOR_MINOR} found in repo" >&2; exit 1; }

    if [ "${CLIENT_ONLY}" -eq 1 ]; then
        PACKAGES="mariadb-client=${PKG_VER}"
    else
        PACKAGES="mariadb-server=${PKG_VER} mariadb-client=${PKG_VER}"
    fi
else
    if [ "${CLIENT_ONLY}" -eq 1 ]; then
        PACKAGES="mariadb-client"
    else
        PACKAGES="mariadb-server mariadb-client"
    fi
fi

CACHE_ARGS=""
[ "${BYPASS_CACHE}" -eq 1 ] && CACHE_ARGS="--bypass-cache"

until "${NALA_WRAPPER}" ${CACHE_ARGS} --machine-type "${MACHINE_ROLE}" install -y ${PACKAGES}
do
    echo "Package lock is busy. Retrying in 5 seconds..."
    sleep 5
done

# 4. Exit early if --client-only
if [ "${CLIENT_ONLY}" -eq 1 ]; then
    echo "MariaDB client ready (installed: $(mariadb --version))"
    exit 0
fi

# 5. Write port & bind-address override (server mode only)
mkdir -p /etc/mysql/mariadb.conf.d
cat > "${CONFIG_FILE}" <<EOF
[mysqld]
port = ${MARIADB_PORT}
bind-address = ${BIND_ADDRESS}
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci
symbolic-links = 0
EOF

# 6. Restart and wait until ready
systemctl enable --now mariadb.service
systemctl restart mariadb.service
for i in $(seq 1 30); do
    mariadb-admin ping --silent >/dev/null 2>&1 && break
    sleep 1
done

mariadb-admin ping --silent >/dev/null 2>&1 || { echo "ERROR: MariaDB failed to start" >&2; exit 1; }
echo "MariaDB ready on ${BIND_ADDRESS}:${MARIADB_PORT} (installed: $(mariadb --version))"

