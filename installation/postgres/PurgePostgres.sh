#!/bin/sh
set -eu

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

# ==================================================
# Purge existing PostgreSQL installations
# Debian / Ubuntu
# POSIX shell
# ==================================================

REMOVE_DATA=0

log() {
        echo ""
        echo "==> $*"
}

die() {
        echo "ERROR: $*" >&2
        exit 1
}

# ==================================================
# Arguments
# ==================================================

while [ "$#" -gt 0 ]; do
        case "$1" in
                --remove-data)
                        REMOVE_DATA=1
                        shift
                        ;;
                -h|--help)
                        echo "Usage: $0 [--remove-data]"
                        exit 0
                        ;;
                *)
                        die "Unknown argument: $1"
                        ;;
        esac
done

# ==================================================
# Root and dependency checks
# ==================================================

[ "$(id -u)" -eq 0 ] ||
        die "Run as root."

command -v dpkg-query >/dev/null 2>&1 ||
        die "dpkg-query is required."

command -v systemctl >/dev/null 2>&1 ||
        die "systemctl is required."

command -v apt-get >/dev/null 2>&1 ||
        die "apt-get is required."

# ==================================================
# Stop existing services
# ==================================================

log "Stopping PostgreSQL services"

for SERVICE in \
        postgresql.service \
        "postgresql@*.service"
do
        systemctl stop "$SERVICE" 2>/dev/null || true
        systemctl disable "$SERVICE" 2>/dev/null || true
done

# ==================================================
# Discover installed PostgreSQL packages
# ==================================================

log "Discovering installed PostgreSQL packages"

PACKAGES=$(
        dpkg-query -W \
                -f='${db:Status-Abbrev} ${binary:Package}\n' 2>/dev/null |
                awk '
        $1 ~ /^ii/ {
                p = $2
                sub(/:.*/, "", p)

                if (p == "postgresql" ||
                        p ~ /^postgresql-[0-9]+/ ||
                        p ~ /^postgresql-client/ ||
                        p ~ /^postgresql-common/ ||
                        p ~ /^postgresql-contrib/) {
                                print $2
                        }
        }
' |
        sort -u
)

if [ -n "$PACKAGES" ]; then

        log "Packages selected for removal"

        printf '%s\n' "$PACKAGES"

        log "Checking package dependencies"

        for PACKAGE in $PACKAGES; do
                echo ""
                echo "Reverse dependencies of $PACKAGE:"
                apt-cache rdepends --installed "$PACKAGE" 2>/dev/null |
                        sed -n '1,15p' || true
        done

        log "Purging PostgreSQL packages"

        # Do not use autoremove: unrelated applications may depend
        # on packages which are no longer marked as required.

        # shellcheck disable=SC2086
        DEBIAN_FRONTEND=noninteractive \
                apt-get -o DPkg::Lock::Timeout=120 \
                purge -y $PACKAGES ||
                die "APT package purge failed."

else

        log "No matching PostgreSQL packages installed"

fi

# ==================================================
# Remove custom systemd units
# ==================================================

log "Removing custom systemd services"

for UNIT in \
        /etc/systemd/system/postgresql.service \
        /etc/systemd/system/postgresql.service.d \
        /etc/systemd/system/postgresql@.service.d
do
        rm -rf "$UNIT"
done

# ==================================================
# Remove service symlinks
# ==================================================

log "Removing systemd service symlinks"

for LINK in \
        /etc/systemd/system/multi-user.target.wants/postgresql.service
do
        rm -f "$LINK"
done

systemctl daemon-reload
systemctl reset-failed || true

# ==================================================
# Remove custom binary installations
# ==================================================

log "Removing custom binary installations"

rm -rf /opt/postgres

# ==================================================
# Remove known custom executable symlinks
# ==================================================

log "Removing custom executable links"

for FILE in \
        /usr/sbin/postgres \
        /usr/sbin/initdb \
        /usr/sbin/pg_ctl \
        /usr/bin/psql \
        /usr/bin/pg_dump \
        /usr/bin/pg_dumpall \
        /usr/bin/pg_restore \
        /usr/bin/pg_isready \
        /usr/bin/createdb \
        /usr/bin/dropdb \
        /usr/bin/createuser \
        /usr/bin/dropuser
do
        if [ -L "$FILE" ]; then
                TARGET=$(readlink -f "$FILE" 2>/dev/null || true)

                case "$TARGET" in
                        /opt/postgres/*|/nix/store/*|/gnu/store/*)
                                rm -f "$FILE"
                                ;;
                esac
        fi
done

# ==================================================
# Remove dynamic linker config, configuration and logs
# ==================================================

log "Removing configuration, dynamic linker entry, and logs"

rm -f /etc/ld.so.conf.d/postgres.conf
ldconfig 2>/dev/null || true

rm -rf \
        /etc/postgresql \
        /etc/postgresql-common \
        /var/log/postgresql \
        /run/postgresql

# ==================================================
# Remove database files (only when --remove-data is set)
# ==================================================

if [ "$REMOVE_DATA" -eq 1 ]; then
        log "Removing database data"

        if [ -d /var/lib/postgresql ]; then
                rm -rf /var/lib/postgresql ||
                        die "Failed to remove /var/lib/postgresql"
        fi
else
        log "Preserving database data directory (/var/lib/postgresql)"
fi

# ==================================================
# Final checks
# ==================================================

log "Checking remaining services"

systemctl is-active postgresql.service 2>/dev/null &&
        die "PostgreSQL is still running." || true

log "Purge completed successfully"

echo ""
echo "PostgreSQL purge completed."
echo ""

if [ "$REMOVE_DATA" -eq 0 ]; then
        echo "Database data was preserved."
else
        echo "Database data was deleted."
fi

echo ""
