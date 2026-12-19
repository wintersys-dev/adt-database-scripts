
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

BASE="/opt/mariadb"
RELEASES="$BASE/releases"
CURRENT="$BASE/current"
MARIADB_BIN="/usr/bin/mariadb"
MARIADBD_BIN="/usr/sbin/mariadbd"
MARIADB_ADMIN_BIN="/usr/bin/mariadb-admin"

driver_check_dependencies() {
        [ -n "$MARIADB_VERSION" ] || die "--version is required for --driver tarball"
        for CMD in wget tar sha256sum ldconfig; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done
        RELEASE_NAME="mariadb-${MARIADB_VERSION}-linux-systemd-${ARCH}"
        RELEASE_DIR="$RELEASES/$RELEASE_NAME"
        ARCHIVE="${RELEASE_NAME}.tar.gz"
        URL="https://archive.mariadb.org/mariadb-${MARIADB_VERSION}/bintar-linux-systemd-${ARCH}"
}

driver_check_existing() {
        [ ! -e "$CURRENT" ] && [ ! -L "$CURRENT" ] || die "Existing installation: $CURRENT"
        [ "$CLIENT_ONLY" -eq 1 ] || [ ! -e "$UNIT" ] || die "Existing service: $UNIT"
}

driver_acquire_software() {

        log "Downloading $ARCHIVE and sha256sums.txt"
        wget --spider -q "$URL/$ARCHIVE" || die "Archive not found on mirror: $URL/$ARCHIVE"
        wget -q -O "$TMP/sha256sums.txt" "$URL/sha256sums.txt" || die "Failed to download sha256sums.txt"
        EXPECTED_SHA="$(awk -v f="$ARCHIVE" '{n=$2; sub(/^\*/,"",n); sub(/^.*\//,"",n); if(n==f){print $1; exit}}' "$TMP/sha256sums.txt")"
        [ -n "$EXPECTED_SHA" ] || die "Checksum not found for $ARCHIVE"

        wget -q -O "$TMP/$ARCHIVE" "$URL/$ARCHIVE" || die "Download failed: $ARCHIVE"
        printf '%s  %s\n' "$EXPECTED_SHA" "$TMP/$ARCHIVE" | sha256sum -c - || die "SHA256 verification failed"

}

driver_install_software() {
        DECOMPRESS="gzip -dc"
        command -v pigz >/dev/null 2>&1 && DECOMPRESS="pigz -dc"

        if [ "$CLIENT_ONLY" -eq 1 ]; then
                mkdir -p "$RELEASE_DIR"
                $DECOMPRESS "$TMP/$ARCHIVE" | tar -xf - -C "$RELEASE_DIR" --strip-components=1 \
                        --wildcards '*/bin/mariadb' '*/bin/mariadb-admin' '*/bin/mariadb-dump' '*/bin/mariadb-check' '*/lib/*'
        else
                mkdir -p "$RELEASES"
                $DECOMPRESS "$TMP/$ARCHIVE" | tar -xf - -C "$RELEASES"
        fi

        chown -R root:root "$RELEASE_DIR"
        chmod -R 755 "$BASE" "$RELEASES" "$RELEASE_DIR"
        ln -sfn "$RELEASE_DIR" "$CURRENT"

        if [ -d "$CURRENT/lib" ]; then
                printf '%s\n' "$CURRENT/lib" > /etc/ld.so.conf.d/mariadb.conf
                ldconfig
        fi

        ln -sf "$CURRENT/bin/mariadb" /usr/bin/mariadb
        ln -sf /usr/bin/mariadb /usr/bin/mysql
        ln -sf "$CURRENT/bin/mariadb-admin" /usr/bin/mariadb-admin
        ln -sf "$CURRENT/bin/mariadb-dump" /usr/bin/mariadb-dump
        ln -sf "$CURRENT/bin/mariadb-check" /usr/bin/mariadb-check

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                ln -sf "$CURRENT/bin/mariadbd" /usr/sbin/mariadbd
                ln -sf "$CURRENT/bin/mariadbd" /usr/sbin/mysqld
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
        "$CURRENT/scripts/mariadb-install-db" --no-defaults --user=mysql --basedir="$CURRENT" --datadir="$DATADIR" \
                --auth-root-authentication-method=socket --skip-test-db
}

driver_register_services() {
        cat > "$UNIT" <<'EOF'
[Unit]
Description=MariaDB database server
After=network.target

[Service]
Type=notify
NotifyAccess=main
User=mysql
Group=mysql
RuntimeDirectory=mysqld
RuntimeDirectoryMode=0755
ExecStart=/usr/sbin/mariadbd --defaults-file=/etc/mysql/my.cnf
TimeoutStartSec=60
Restart=on-failure
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
        chmod 644 "$UNIT"
}
