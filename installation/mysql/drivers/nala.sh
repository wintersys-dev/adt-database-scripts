#!/bin/sh

NALA_WRAPPER="${HOME}/installation/nala_wrapper.sh"

MYSQL_BIN="/usr/bin/mysql"
MYSQLD_BIN="/usr/sbin/mysqld"
MYSQLADMIN_BIN="/usr/bin/mysqladmin"

REPO_SUB="repo"
REPO_DOM="mysql.com"
REPO_HOST="${REPO_SUB}.${REPO_DOM}"
GPG_URL="https://${REPO_HOST}/RPM-GPG-KEY-mysql-2025"
KEYRING="/usr/share/keyrings/mysql-archive-keyring.gpg"
EXPECTED_KEY_FINGERPRINT="BCA43417C3B485DD128EC6D4B7B3B788A8D3785C"

LOOKUP=""
ROLE=""
MAJOR_MINOR=""
REPO_SERIES=""
OS_CODENAME=""
OS_ID=""
REPO_URL=""

# ==================================================
# Dependency checks
# ==================================================

driver_check_dependencies() {
        [ -x "$NALA_WRAPPER" ] || die "Missing nala_wrapper.sh: $NALA_WRAPPER"

        for CMD in apt-cache dpkg-query curl gpg awk grep cut nala debconf-set-selections; do
                command -v "$CMD" >/dev/null 2>&1 || die "Missing dependency: $CMD"
        done

        if [ "$CLIENT_ONLY" -eq 1 ]; then
                LOOKUP="mysql-community-client"
                ROLE="webserver"
        else
                LOOKUP="mysql-community-server"
                ROLE="database"
        fi

        MAJOR_MINOR="8.4"
        [ -n "$MYSQL_VERSION" ] && MAJOR_MINOR="$(printf '%s' "$MYSQL_VERSION" | cut -d. -f1,2)"

        REPO_SERIES="mysql-${MAJOR_MINOR}"
        [ "$MAJOR_MINOR" = "8.4" ] && REPO_SERIES="mysql-8.4-lts"
}

# ==================================================
# Existing installation checks
# ==================================================

driver_check_existing() {
        if dpkg-query -W -f='${db:Status-Abbrev}' "$LOOKUP" 2>/dev/null | grep -q '^ii'; then
                die "$LOOKUP is already installed"
        fi
}

driver_acquire_software() {
        log "Detecting operating system"

        OS_ID="$(awk -F= '/^ID=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"
        OS_CODENAME="$(awk -F= '/^VERSION_CODENAME=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)"

        [ -n "$OS_ID" ] || die "Unable to detect operating system"
        [ -n "$OS_CODENAME" ] || die "Unable to detect OS codename"

        case "$OS_ID" in
                debian) REPO_URL="http://${REPO_HOST}/apt/debian/" ;;
                ubuntu) REPO_URL="http://${REPO_HOST}/apt/ubuntu/" ;;
                *)      die "Unsupported distribution: $OS_ID" ;;
        esac

        if ! curl -fsI "${REPO_URL}dists/${OS_CODENAME}/Release" >/dev/null 2>&1; then
                case "$OS_ID" in
                        debian) FALLBACK_CODENAME="bookworm" ;;
                        ubuntu) FALLBACK_CODENAME="noble" ;;
                esac
                log "Oracle repo has no dists/${OS_CODENAME} yet; mapping to ${FALLBACK_CODENAME}"
                OS_CODENAME="$FALLBACK_CODENAME"
        fi

        if ! apt-cache madison "$LOOKUP" 2>/dev/null | grep -q "${MYSQL_VERSION:-$MAJOR_MINOR}"; then
                log "Configuring Oracle MySQL repository"
                mkdir -p /usr/share/keyrings

                curl -fsSL "$GPG_URL" -o "$TMP/mysql-archive-key.asc" </dev/null ||
                        die "Failed to download Oracle MySQL signing key"

                ACTUAL_FINGERPRINT="$(
                        gpg --show-keys --with-colons "$TMP/mysql-archive-key.asc" |
                                awk -F: '$1 == "fpr" { print $10; exit }'
                )"

                [ "$ACTUAL_FINGERPRINT" = "$EXPECTED_KEY_FINGERPRINT" ] ||
                        die "Oracle MySQL signing key fingerprint mismatch"

                gpg --dearmor --yes -o "$TMP/mysql-archive-keyring.gpg" "$TMP/mysql-archive-key.asc" ||
                        die "Failed to generate Oracle MySQL keyring"

                install -m 644 "$TMP/mysql-archive-keyring.gpg" "$KEYRING"

                printf 'deb [signed-by=%s] %s %s %s\n' \
                        "$KEYRING" "$REPO_URL" "$OS_CODENAME" "$REPO_SERIES" > /etc/apt/sources.list.d/mysql.list

                log "Updating package repositories"
                DEBIAN_FRONTEND=noninteractive nala update </dev/null ||
                        die "Failed to update Nala repositories"
        fi

        apt-cache madison "$LOOKUP" | grep -q . ||
                die "No packages available for $LOOKUP in Oracle repository"
}


# ==================================================
# Install MySQL packages
# ==================================================

driver_install_software() {
        log "Resolving MySQL package version"

        PKG_VER=""

        if [ -n "$MYSQL_VERSION" ]; then
                PKG_VER="$(
                        apt-cache madison "$LOOKUP" |
                                awk -F'|' -v v="$MYSQL_VERSION" '
                                        {
                                                gsub(/^[ \t]+|[ \t]+$/, "", $2)
                                                if (index($2, v "-") == 1) {
                                                        print $2
                                                        exit
                                                }
                                        }
                                '
                )"

                if [ -z "$PKG_VER" ]; then
                        PKG_VER="$(
                                apt-cache madison "$LOOKUP" |
                                        awk -F'|' -v v="$MAJOR_MINOR" '
                                                {
                                                        gsub(/^[ \t]+|[ \t]+$/, "", $2)
                                                        if (index($2, v ".") == 1) {
                                                                print $2
                                                                exit
                                                        }
                                                }
                                        '
                        )"
                fi

                [ -n "$PKG_VER" ] || die "Version $MYSQL_VERSION not found in Oracle MySQL repository"

                log "Selected MySQL package version: $PKG_VER"

                if [ "$CLIENT_ONLY" -eq 1 ]; then
                        PKGS="mysql-community-client=$PKG_VER"
                else
                        PKGS="mysql-community-server=$PKG_VER mysql-community-client=$PKG_VER"
                fi
        else
                if [ "$CLIENT_ONLY" -eq 1 ]; then
                        PKGS="mysql-community-client"
                else
                        PKGS="mysql-community-server mysql-community-client"
                fi
        fi

        if [ "$CLIENT_ONLY" -eq 0 ]; then
                printf 'mysql-community-server mysql-community-server/root-pass password \n' | debconf-set-selections
                printf 'mysql-community-server mysql-community-server/re-root-pass password \n' | debconf-set-selections
        fi

        log "Installing Oracle MySQL using Nala"

        NALA_ARGS=""
        [ "${BYPASS_CACHE:-0}" -eq 1 ] && NALA_ARGS="--bypass-cache"

        "$NALA_WRAPPER" --machine-type "$ROLE" $NALA_ARGS install -y $PKGS
}

# ==================================================
# Backend configuration & service registration
# ==================================================

driver_configure_backend() { :; }
driver_register_services() { :; }
