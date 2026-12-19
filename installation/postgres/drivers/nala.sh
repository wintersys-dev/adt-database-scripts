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

NALA_WRAPPER="${HOME}/installation/nala_wrapper.sh"

PSQL_BIN="/usr/bin/psql"
PG_ISREADY_BIN="/usr/bin/pg_isready"

# Split URLs so browser auto-linkers never truncate them
PGDG_WEB_SUB="www"
PGDG_APT_SUB="apt"
PGDG_DOM="postgresql.org"
GPG_URL="https://${PGDG_WEB_SUB}.${PGDG_DOM}/media/keys/ACCC4CF8.asc"
REPO_URL="https://${PGDG_APT_SUB}.${PGDG_DOM}/pub/repos/apt"

KEYRING="/usr/share/postgresql-common/pgdg/apt.postgresql.org.gpg"
EXPECTED_KEY_FINGERPRINT="B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8"

ROLE=""
OS_ID=""
OS_CODENAME=""

# ==================================================
# Dependency checks
# ==================================================

driver_check_dependencies() {
        [ -x "$NALA_WRAPPER" ] || die "Missing nala_wrapper.sh: $NALA_WRAPPER"

        for CMD in apt-cache dpkg-query curl gpg awk grep sed cut nala install; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done

        if [ "$CLIENT_ONLY" -eq 1 ]; then
                ROLE="webserver"
        else
                ROLE="database"
        fi

        # Default to PostgreSQL 17 if no --version is passed
        RESOLVED_PG_MAJOR="17"
        if [ -n "$PG_VERSION" ]; then
                RESOLVED_PG_MAJOR="$(printf '%s' "$PG_VERSION" | cut -d. -f1)"
        fi
}

# ==================================================
# Existing installation checks
# ==================================================

driver_check_existing() {
        if [ "$CLIENT_ONLY" -eq 1 ]; then
                TARGET_CHECK="postgresql-client-${RESOLVED_PG_MAJOR}"
        else
                TARGET_CHECK="postgresql-${RESOLVED_PG_MAJOR}"
        fi

        if dpkg-query -W -f='${db:Status-Abbrev}' "$TARGET_CHECK" 2>/dev/null | grep -q '^ii'; then
                die "$TARGET_CHECK is already installed"
        fi
}

# ==================================================
# Acquire PGDG repository and package metadata
# ==================================================

driver_acquire_software() {
        log "Detecting operating system"

        OS_ID="$(awk -F= '/^ID=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"
        OS_CODENAME="$(awk -F= '/^VERSION_CODENAME=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"

        [ -n "$OS_ID" ] || die "Unable to detect operating system"
        [ -n "$OS_CODENAME" ] || die "Unable to detect OS codename"

        case "$OS_ID" in
                debian|ubuntu) ;;
                *) die "Unsupported distribution: $OS_ID" ;;
        esac

        # Probe PGDG release file; fall back to latest LTS codename if a brand-new OS isn't published yet
        if ! curl -fsI "${REPO_URL}/dists/${OS_CODENAME}-pgdg/Release" >/dev/null 2>&1; then
                case "$OS_ID" in
                        debian) FALLBACK_CODENAME="bookworm" ;;
                        ubuntu) FALLBACK_CODENAME="noble" ;;
                esac
                log "PGDG repo has no dists/${OS_CODENAME}-pgdg yet; mapping to ${FALLBACK_CODENAME}"
                OS_CODENAME="$FALLBACK_CODENAME"
        fi

        TARGET_PKG="postgresql-${RESOLVED_PG_MAJOR}"
        [ "$CLIENT_ONLY" -eq 1 ] && TARGET_PKG="postgresql-client-${RESOLVED_PG_MAJOR}"

        if ! apt-cache madison "$TARGET_PKG" 2>/dev/null | grep -q .; then
                log "Configuring official PostgreSQL PGDG repository"
                install -d /usr/share/postgresql-common/pgdg

                curl -fsSL "$GPG_URL" -o "$TMP/pgdg-key.asc" </dev/null ||
                        die "Failed to download PostgreSQL PGDG signing key"

                ACTUAL_FINGERPRINT="$(
                        gpg --show-keys --with-colons "$TMP/pgdg-key.asc" |
                                awk -F: '$1 == "fpr" { print $10; exit }'
                )"

                [ "$ACTUAL_FINGERPRINT" = "$EXPECTED_KEY_FINGERPRINT" ] ||
                        die "PostgreSQL PGDG signing key fingerprint mismatch"

                gpg --dearmor --yes -o "$TMP/apt.postgresql.org.gpg" "$TMP/pgdg-key.asc" ||
                        die "Failed to generate PostgreSQL PGDG keyring"

                install -m 644 "$TMP/apt.postgresql.org.gpg" "$KEYRING"

                printf 'deb [signed-by=%s] %s %s-pgdg main\n' \
                        "$KEYRING" "$REPO_URL" "$OS_CODENAME" > /etc/apt/sources.list.d/pgdg.list

                log "Updating package repositories"
                DEBIAN_FRONTEND=noninteractive nala update </dev/null ||
                        die "Failed to update Nala repositories"
        fi

        apt-cache madison "$TARGET_PKG" | grep -q . ||
                die "Package $TARGET_PKG not found in PostgreSQL PGDG repository"
}

# ==================================================
# Install PostgreSQL packages
# ==================================================

driver_install_software() {
        if [ "$CLIENT_ONLY" -eq 1 ]; then
                PKGS="postgresql-client-${RESOLVED_PG_MAJOR}"
        else
                PKGS="postgresql-${RESOLVED_PG_MAJOR} postgresql-client-${RESOLVED_PG_MAJOR}"
        fi

        log "Installing PostgreSQL ${RESOLVED_PG_MAJOR} using Nala"

        NALA_ARGS=""
        [ "${BYPASS_CACHE:-0}" -eq 1 ] && NALA_ARGS="--bypass-cache"

        "$NALA_WRAPPER" --machine-type "$ROLE" $NALA_ARGS install -y $PKGS
}

# ==================================================
# Backend configuration & service registration
# ==================================================

driver_configure_backend() {
        PG_CONF="/etc/postgresql/${RESOLVED_PG_MAJOR}/main/postgresql.conf"
        PG_HBA="/etc/postgresql/${RESOLVED_PG_MAJOR}/main/pg_hba.conf"

        [ -f "$PG_CONF" ] || die "PostgreSQL configuration not found: $PG_CONF"

        sed -i "s/^#\?listen_addresses.*/listen_addresses = '${BIND_ADDRESS}'/" "$PG_CONF"
        sed -i "s/^#\?port.*/port = ${PG_PORT}/" "$PG_CONF"
        sed -i "s/^#\?password_encryption.*/password_encryption = scram-sha-256/" "$PG_CONF"

        if [ -f "$PG_HBA" ] && [ "$BIND_ADDRESS" != "127.0.0.1" ]; then
                if ! grep -q '10\.0\.0\.0/8' "$PG_HBA"; then
                        printf 'host    all             all             10.0.0.0/8              scram-sha-256\n' >> "$PG_HBA"
                fi
        fi
}

driver_register_services() {
        :
}
