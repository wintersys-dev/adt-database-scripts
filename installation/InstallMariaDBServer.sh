#!/bin/sh
set -eu

MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"
CONFIG_FILE="/etc/mysql/mariadb.conf.d/99-provisioning.cnf"

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)      MARIADB_VERSION="$2"; shift 2 ;;
        --port)         MARIADB_PORT="$2"; shift 2 ;;
        --bind-address) BIND_ADDRESS="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: $0 [--version VERSION] [--port PORT] [--bind-address ADDRESS]"
            exit 0
            ;;
        *)
            echo "ERROR: Unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

# 1. Install MariaDB (uses exact version if specified, otherwise repo default)
DEBIAN_FRONTEND=noninteractive nala update </dev/null
if [ -n "${MARIADB_VERSION}" ]; then
    PKG_VER="$(apt-cache madison mariadb-server | awk -F'|' -v v="${MARIADB_VERSION}" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
    [ -n "${PKG_VER}" ] || { echo "ERROR: Version ${MARIADB_VERSION} not found in repo" >&2; exit 1; }
    DEBIAN_FRONTEND=noninteractive nala install -y "mariadb-server=${PKG_VER}" "mariadb-client=${PKG_VER}" </dev/null
else
    DEBIAN_FRONTEND=noninteractive nala install -y mariadb-server mariadb-client </dev/null
fi

# 2. Write port & bind-address override
mkdir -p /etc/mysql/mariadb.conf.d
cat > "${CONFIG_FILE}" <<EOF
[mysqld]
port = ${MARIADB_PORT}
bind-address = ${BIND_ADDRESS}
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci
symbolic-links = 0
EOF

# 3. Restart and wait until ready
systemctl enable --now mariadb.service
systemctl restart mariadb.service
for i in $(seq 1 30); do
    mariadb-admin ping --silent >/dev/null 2>&1 && break
    sleep 1
done

mariadb-admin ping --silent >/dev/null 2>&1 || { echo "ERROR: MariaDB failed to start" >&2; exit 1; }
echo "MariaDB ready on ${BIND_ADDRESS}:${MARIADB_PORT}"

