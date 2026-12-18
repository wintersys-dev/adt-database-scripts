#!/bin/sh
set -eu

HOME="$(cat /home/homedir.dat 2>/dev/null)"
NALA_WRAPPER="${HOME}/installation/nala_wrapper.sh"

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

# 1. Configure official MariaDB repository if --version is specified
if [ -n "${MARIADB_VERSION}" ]; then
    MAJOR_MINOR="$(printf '%s' "${MARIADB_VERSION}" | cut -d. -f1,2)"
    wget -qO - https://mariadb.com | /bin/sh -s -- --mariadb-server-version="mariadb-${MAJOR_MINOR}" </dev/null
    DEBIAN_FRONTEND=noninteractive nala update </dev/null
fi

# 2. Try exact version first; fall back to major.minor series (e.g. 11.8.10 -> 11.8)
if [ -n "${MARIADB_VERSION}" ]; then
    PKG_VER="$(apt-cache madison mariadb-server | awk -F'|' -v v="${MARIADB_VERSION}" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
    if [ -z "${PKG_VER}" ]; then
        MAJOR_MINOR="$(printf '%s' "${MARIADB_VERSION}" | cut -d. -f1,2)"
        echo "Exact version ${MARIADB_VERSION} not found; falling back to ${MAJOR_MINOR} series..."
        PKG_VER="$(apt-cache madison mariadb-server | awk -F'|' -v v="${MAJOR_MINOR}" '$2 ~ v {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')"
    fi
    [ -n "${PKG_VER}" ] || { echo "ERROR: Neither ${MARIADB_VERSION} nor ${MAJOR_MINOR} found in repo" >&2; exit 1; }
    until "${NALA_WRAPPER}" --machine-type database install -y "mariadb-server=${PKG_VER}" "mariadb-client=${PKG_VER}"
    do
        echo "Package lock is busy. Retrying in 5 seconds..."
        sleep 5
    done
else
    until "${NALA_WRAPPER}" --machine-type database install -y mariadb-server mariadb-client
    do
        echo "Package lock is busy. Retrying in 5 seconds..."
        sleep 5
    done
fi

# 3. Write port & bind-address override
mkdir -p /etc/mysql/mariadb.conf.d
cat > "${CONFIG_FILE}" <<EOF
[mysqld]
port = ${MARIADB_PORT}
bind-address = ${BIND_ADDRESS}
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci
symbolic-links = 0
EOF

# 4. Restart and wait until ready
systemctl enable --now mariadb.service
systemctl restart mariadb.service
for i in $(seq 1 30); do
    mariadb-admin ping --silent >/dev/null 2>&1 && break
    sleep 1
done

mariadb-admin ping --silent >/dev/null 2>&1 || { echo "ERROR: MariaDB failed to start" >&2; exit 1; }
echo "MariaDB ready on ${BIND_ADDRESS}:${MARIADB_PORT} (installed: $(mariadb --version))"



