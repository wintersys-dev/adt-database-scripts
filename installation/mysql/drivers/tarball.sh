BASE="/opt/mysql"
RELEASES="$BASE/releases"
CURRENT="$BASE/current"
MYSQL_BIN="/usr/bin/mysql"
MYSQLD_BIN="/usr/sbin/mysqld"
MYSQLADMIN_BIN="/usr/bin/mysqladmin"

driver_check_dependencies() {
        [ -n "$MYSQL_VERSION" ] || die "--version is required for --driver tarball (e.g. 8.4.4)"
        for CMD in wget tar xz md5sum ldconfig; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done
        MAJOR_MINOR="$(printf '%s' "$MYSQL_VERSION" | cut -d. -f1,2)"
        RELEASE_NAME="mysql-${MYSQL_VERSION}-linux-glibc2.28-${ARCH}"
        RELEASE_DIR="$RELEASES/$RELEASE_NAME"
        ARCHIVE="${RELEASE_NAME}.tar.xz"
        URL="https://cdn.mysql.com/archives/mysql-${MAJOR_MINOR}"

        if ! ldconfig -p | grep -q 'libaio\.so\.1'; then
                DEBIAN_FRONTEND=noninteractive apt-get update -qq </dev/null >/dev/null 2>&1 || true
                DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends libaio1t64 libnuma1 libncurses6 </dev/null >/dev/null 2>&1 ||
                        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends libaio1 libnuma1 libncurses6 </dev/null >/dev/null 2>&1 || true

                LIB_DIR="/usr/lib/$(uname -m)-linux-gnu"
                if [ ! -e "${LIB_DIR}/libaio.so.1" ] && [ -e "${LIB_DIR}/libaio.so.1t64" ]; then
                        ln -s "${LIB_DIR}/libaio.so.1t64" "${LIB_DIR}/libaio.so.1"
                fi
                ldconfig
        fi
}

driver_check_existing() {
        [ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] || die "Existing installation: $CURRENT"
        [ "$CLIENT_ONLY" -eq 1 ] || [ ! -e "$UNIT" ] || die "Existing service: $UNIT"
}


driver_acquire_software() {
        CDN_SUB="cdn"
        CDN_DOM="mysql.com"
        ACTIVE_URL="https://${CDN_SUB}.${CDN_DOM}/Downloads/MySQL-${MAJOR_MINOR}"
        ARCHIVE_URL="https://${CDN_SUB}.${CDN_DOM}/archives/mysql-${MAJOR_MINOR}"

        if wget --spider -q "${ACTIVE_URL}/${ARCHIVE}"; then
                URL="${ACTIVE_URL}"
        elif wget --spider -q "${ARCHIVE_URL}/${ARCHIVE}"; then
                URL="${ARCHIVE_URL}"
        else
                die "Archive not found on active or archive mirrors: ${ARCHIVE}"
        fi

        log "Downloading $ARCHIVE and MD5 manifest to $TMP"
        wget -q -O "$TMP/${ARCHIVE}.md5" "${URL}/${ARCHIVE}.md5" || die "Failed to download ${ARCHIVE}.md5"
        EXPECTED_MD5="$(awk '{print $1; exit}' "$TMP/${ARCHIVE}.md5")"
        [ -n "$EXPECTED_MD5" ] || die "Checksum not found in ${ARCHIVE}.md5"

        wget -q -O "$TMP/$ARCHIVE" "${URL}/${ARCHIVE}" || die "Download failed: $ARCHIVE"
        printf '%s  %s\n' "$EXPECTED_MD5" "$TMP/$ARCHIVE" | md5sum -c - || die "MD5 verification failed"

}


driver_install_software() {
        if [ "$CLIENT_ONLY" -eq 1 ]; then
                mkdir -p "$RELEASE_DIR"
                xz -dc "$TMP/$ARCHIVE" | tar -xf - -C "$RELEASE_DIR" --strip-components=1 \
                        --wildcards '*/bin/mysql' '*/bin/mysqladmin' '*/bin/mysqldump' '*/bin/mysqlcheck' '*/lib/*'
        else
                mkdir -p "$RELEASES"
                xz -dc "$TMP/$ARCHIVE" | tar -xf - -C "$RELEASES"
        fi

        chown -R root:root "$RELEASE_DIR"
        chmod -R 755 "$BASE" "$RELEASES" "$RELEASE_DIR"
        ln -sfn "$RELEASE_DIR" "$CURRENT"

        if [ -d "$CURRENT/lib" ]; then
                printf '%s\n' "$CURRENT/lib" > /etc/ld.so.conf.d/mysql.conf
                ldconfig
        fi

        ln -sf "$CURRENT/bin/mysql" /usr/bin/mysql
        ln -sf "$CURRENT/bin/mysqladmin" /usr/bin/mysqladmin
        ln -sf "$CURRENT/bin/mysqldump" /usr/bin/mysqldump
        ln -sf "$CURRENT/bin/mysqlcheck" /usr/bin/mysqlcheck

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                ln -sf "$CURRENT/bin/mysqld" /usr/sbin/mysqld
        fi
}

driver_configure_backend() {
        [ "$CLIENT_ONLY" -eq 0 ] || return 0
        cat >> "$CONFIG_FILE" <<EOF
user = mysql
basedir = $CURRENT
datadir = $DATADIR
socket = /run/mysqld/mysqld.sock
pid-file = /run/mysqld/mysqld.pid
log-error = $LOGDIR/error.log
EOF
"$CURRENT/bin/mysqld" --defaults-file=/etc/mysql/my.cnf --initialize-insecure --user=mysql --datadir="$DATADIR"
}

driver_register_services() {
        cat > "$UNIT" <<'EOF'
[Unit]
Description=Oracle MySQL Community Server
After=network.target

[Service]
Type=notify
NotifyAccess=main
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/sbin/mysqld --defaults-file=/etc/mysql/my.cnf
TimeoutStartSec=60
Restart=on-failure
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
chmod 644 "$UNIT"
}
