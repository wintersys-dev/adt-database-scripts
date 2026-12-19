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
# Purge existing MySQL and MariaDB installations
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
# Root check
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

log "Stopping MySQL and MariaDB services"

for SERVICE in \
        mariadb.service \
        mysql.service \
        mysqld.service
do
        systemctl stop "$SERVICE" 2>/dev/null || true
        systemctl disable "$SERVICE" 2>/dev/null || true
done

# ==================================================
# Discover installed server/client packages
# ==================================================

log "Discovering installed MySQL/MariaDB packages"


PACKAGES=$(
        dpkg-query -W \
                -f='${db:Status-Abbrev} ${binary:Package}\n' 2>/dev/null |
                awk '
        $1 ~ /^ii/ {
                p = $2
                sub(/:.*/, "", p)

                if (p ~ /^mariadb-/ ||
                        p ~ /^mysql-/ ||
                        p ~ /^default-mysql-/ ||
                        p ~ /^percona-server-/) {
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

                log "Purging MySQL/MariaDB packages"

    # Do not use autoremove: unrelated applications may depend
    # on packages which are no longer marked as required.

    # shellcheck disable=SC2086
    DEBIAN_FRONTEND=noninteractive \
            apt-get -o DPkg::Lock::Timeout=120 \
            purge -y $PACKAGES ||
            die "APT package purge failed."

else

        log "No matching MySQL/MariaDB packages installed"

fi

# ==================================================
# Remove custom systemd units
# ==================================================

log "Removing custom systemd services"

for UNIT in \
        /etc/systemd/system/mariadb.service \
        /etc/systemd/system/mysql.service \
        /etc/systemd/system/mysqld.service \
        /etc/systemd/system/mariadb.service.d \
        /etc/systemd/system/mysql.service.d
do
        rm -rf "$UNIT"
done

# ==================================================
# Remove service symlinks
# ==================================================

log "Removing systemd service symlinks"

for LINK in \
        /etc/systemd/system/multi-user.target.wants/mariadb.service \
        /etc/systemd/system/multi-user.target.wants/mysql.service \
        /etc/systemd/system/multi-user.target.wants/mysqld.service
do
        rm -f "$LINK"
done

systemctl daemon-reload
systemctl reset-failed || true

# ==================================================
# Remove custom binary installations
# ==================================================

log "Removing custom binary installations"

rm -rf \
        /opt/mariadb \
        /opt/mysql

# ==================================================
# Remove known custom executable symlinks
# ==================================================

log "Removing custom executable links"

for FILE in \
        /usr/sbin/mariadbd \
        /usr/sbin/mysqld \
        /usr/bin/mariadb \
        /usr/bin/mariadb-admin \
        /usr/bin/mariadb-dump \
        /usr/bin/mariadb-check \
        /usr/bin/mysql \
        /usr/bin/mysqladmin \
        /usr/bin/mysqldump \
        /usr/bin/mysqlcheck \
        /usr/bin/mysqlshow \
        /usr/bin/mysqlimport \
        /usr/bin/mysqlbinlog
do

        if [ -L "$FILE" ]; then

                TARGET=$(readlink -f "$FILE" 2>/dev/null || true)

                case "$TARGET" in
                        /opt/mysql/*|/opt/mariadb/*)
                                rm -f "$FILE"
                                ;;
                esac

        fi

done

# ==================================================
# Remove configuration and log directories
# ==================================================

log "Removing old configuration and logs"

rm -rf \
        /etc/mysql \
        /var/log/mysql \
        /run/mysqld


# ==================================================
# Remove database files
# ==================================================

log "Removing database data"

if [ -d /var/lib/mysql ]; then
        rm -rf /var/lib/mysql ||
                die "Failed to remove /var/lib/mysql"
fi

mkdir -p /var/lib/mysql
chmod 750 /var/lib/mysql


# ==================================================
# Final checks
# ==================================================

log "Checking remaining services"

systemctl is-active mariadb.service 2>/dev/null &&
        die "MariaDB is still running." || true

systemctl is-active mysql.service 2>/dev/null &&
        die "MySQL is still running." || true

log "Purge completed successfully"

echo ""
echo "MySQL/MariaDB purge completed."
echo ""

if [ "$REMOVE_DATA" -eq 0 ]; then
        echo "Database data was preserved."
else
        echo "Database data was deleted."
fi

echo ""
