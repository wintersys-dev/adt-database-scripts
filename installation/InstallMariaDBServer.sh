#!/bin/sh

set -e
if [ -r /home/homedir.dat ]
then
        HOME="$(cat /home/homedir.dat)"
        [ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

        if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
        then
                "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
                exit 0
        fi

fi

# Install MariaDB using your Nix wrapper (caches /nix/store in S3 and symlinks binaries to /usr/local/bin)
"${HOME}/installation/nix_wrapper.sh" --machine-type database install mariadb

mkdir -p /etc/nix
grep -v '^build-users-group' /etc/nix/nix.conf > /etc/nix/nix.conf.tmp 2>/dev/null || true
echo "build-users-group =" >> /etc/nix/nix.conf.tmp
mv /etc/nix/nix.conf.tmp /etc/nix/nix.conf

MARIADB_BIN="/usr/local/bin/mariadbd"
INSTALL_DB_BIN="/usr/local/bin/mariadb-install-db"
DATA_DIR="/var/lib/mysql"
CONF_DIR="/etc/mysql"
RUN_DIR="/run/mysqld"

if [ ! -x "${MARIADB_BIN}" ] || [ ! -x "${INSTALL_DB_BIN}" ]
then
        echo "ERROR: Nix MariaDB binaries not found in /usr/local/bin." >&2
        exit 1
fi

# 1. Create dedicated mysql system group and user
if ! getent group mysql >/dev/null 2>&1
then
        groupadd -r mysql
fi

if ! id -u mysql >/dev/null 2>&1
then
        useradd -r -g mysql -s /usr/sbin/nologin -d "${DATA_DIR}" mysql
fi

# 2. Create data, config, log, and runtime directories
mkdir -p "${DATA_DIR}" "${CONF_DIR}/conf.d" "${RUN_DIR}" /var/log/mysql
chown -R mysql:mysql "${DATA_DIR}" "${RUN_DIR}" /var/log/mysql
chmod 750 "${DATA_DIR}"

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
DB_PORT="$("${extract_config_value_script}" 'DBPORT')"

# 3. Create base /etc/my.cnf (Nix MariaDB reads /etc/my.cnf by default)
cat << EOF > /etc/my.cnf
[client]
port            = ${DB_PORT}
socket          = /run/mysqld/mysqld.sock

[mysqld]
user            = mysql
pid-file        = /run/mysqld/mysqld.pid
socket          = /run/mysqld/mysqld.sock
port            = ${DB_PORT}
datadir         = /var/lib/mysql
tmpdir          = /tmp
log-error       = /var/log/mysql/error.log
bind-address    = 0.0.0.0

!includedir /etc/mysql/conf.d/
EOF


MARIADB_STORE_DIR="$(dirname "$(dirname "$(readlink -f /usr/local/bin/mariadb-install-db)")")"

"${INSTALL_DB_BIN}" \
        --basedir="${MARIADB_STORE_DIR}" \
        --defaults-file=/etc/my.cnf \
        --user=mysql \
        --datadir="${DATA_DIR}" \
        --auth-root-authentication-method=socket


# 4. Initialize system database tables if not already initialized
#if [ ! -d "${DATA_DIR}/mysql" ]
#then
#       "${INSTALL_DB_BIN}" \
#               --defaults-file=/etc/my.cnf \
#               --user=mysql \
#               --datadir="${DATA_DIR}" \
#               --auth-root-authentication-method=normal
#fi

# 5. Create systemd service unit
cat << 'EOF' > /etc/systemd/system/mariadb.service
[Unit]
Description=MariaDB Database Server (Nix)
After=network.target

[Service]
Type=notify
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/local/bin/mariadbd --defaults-file=/etc/my.cnf
Restart=on-failure
RestartSec=5
LimitNOFILE=32768

[Install]
WantedBy=multi-user.target
EOF

for link in /usr/local/bin/*
do
        [ -L "${link}" ] || continue
        target="$(readlink -f "${link}" 2>/dev/null || true)"
        case "${target}" in
                /nix/store/*)
                        ln -sf "${target}" "${link}"
                        ;;
        esac
done

chmod 755 /nix /nix/store

for bin_file in /nix/var/nix/profiles/per-user/root/profile/bin/*
do
        [ -e "${bin_file}" ] && ln -sf "${bin_file}" "/usr/local/bin/$(basename "${bin_file}")"
done

for link in /usr/local/bin/*
do
        [ -L "${link}" ] || continue
        target="$(readlink -f "${link}" 2>/dev/null || true)"
        case "${target}" in
                /nix/store/*)
                        ln -sf "${target}" "${link}"
                        ;;
        esac
done

# 2. Ensure /nix and /nix/store are world-traversable (0755)
chmod 755 /nix /nix/var /nix/var/nix /nix/var/nix/profiles 2>/dev/null || true
chmod 755 /nix/store

# 6. Enable and start MariaDB
systemctl daemon-reload
systemctl enable --now mariadb

# 2. Restart MariaDB
systemctl restart mariadb
systemctl status mariadb --no-pager
