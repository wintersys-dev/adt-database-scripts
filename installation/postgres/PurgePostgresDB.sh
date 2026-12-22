#!/bin/sh
#: Name:        PurgePostgresDB.sh
#: Purpose:     Purges existing PostgreSQL and Percona PostgreSQL installations.
#: Usage:       PurgePostgresDB.sh [--remove-data] [-h|--help]
set -eu

if [ -r /home/homedir.dat ]
then
        HOME="$(cat /home/homedir.dat)"
        [ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

        if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
        then
                "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
                exit 0
        fi
fi

REMOVE_DATA=0

log() {
        echo ""
        echo "==> $*"
}

die() {
        echo "ERROR: $*" >&2
        exit 1
}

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

[ "$(id -u)" -eq 0 ] || die "Run as root."
command -v dpkg-query >/dev/null 2>&1 || die "dpkg-query is required."
command -v systemctl >/dev/null 2>&1 || die "systemctl is required."
command -v apt-get >/dev/null 2>&1 || die "apt-get is required."

log "Stopping PostgreSQL services"
for SERVICE in postgresql.service "postgresql@*.service" percona-postgresql.service; do
        systemctl stop "$SERVICE" 2>/dev/null || true
        systemctl disable "$SERVICE" 2>/dev/null || true
done

log "Discovering installed PostgreSQL packages"
PACKAGES=$(
        dpkg-query -W -f='${db:Status-Abbrev} ${binary:Package}\n' 2>/dev/null |
                awk '$1 ~ /^ii/ {
                        p = $2; sub(/:.*/, "", p)
                        if (p == "postgresql" || p ~ /^postgresql-[0-9]+/ || p ~ /^postgresql-client/ || p ~ /^postgresql-common/ || p ~ /^postgresql-contrib/ || p ~ /^percona-postgresql/) print $2
                }' | sort -u
)

if [ -n "$PACKAGES" ]; then
        log "Packages selected for removal"
        printf '%s\n' "$PACKAGES"
        DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 purge -y $PACKAGES || die "APT package purge failed."
else
        log "No matching PostgreSQL packages installed"
fi

log "Removing custom systemd services and symlinks"
rm -rf /etc/systemd/system/postgresql.service /etc/systemd/system/postgresql.service.d /etc/systemd/system/postgresql@.service.d \
       /etc/systemd/system/percona-postgresql.service /etc/systemd/system/percona-postgresql.service.d \
       /etc/systemd/system/multi-user.target.wants/postgresql.service /etc/systemd/system/multi-user.target.wants/percona-postgresql.service
systemctl daemon-reload
systemctl reset-failed || true

log "Removing custom binary installations, symlinks, and wrappers"
rm -rf /opt/postgres /opt/pgdistro /opt/percona-perl /opt/percona-python3 /opt/percona-tcl /etc/profile.d/percona-pg.sh

for FILE in /usr/sbin/postgres /usr/sbin/initdb /usr/sbin/pg_ctl /usr/bin/psql /usr/bin/pg_dump /usr/bin/pg_dumpall /usr/bin/pg_restore /usr/bin/pg_isready /usr/bin/createdb /usr/bin/dropdb /usr/bin/createuser /usr/bin/dropuser; do
        if [ -L "$FILE" ]; then
                TARGET=$(readlink -f "$FILE" 2>/dev/null || true)
                case "$TARGET" in
                        /opt/postgres/*|/opt/pgdistro/*|/nix/store/*|/gnu/store/*) rm -f "$FILE" ;;
                esac
        elif [ -f "$FILE" ] && grep -q '/opt/pgdistro/' "$FILE" 2>/dev/null; then
                rm -f "$FILE"
        fi
done

log "Removing configuration, dynamic linker entry, and logs"
rm -f /etc/ld.so.conf.d/postgres.conf
ldconfig 2>/dev/null || true
rm -rf /etc/postgresql /etc/postgresql-common /var/log/postgresql /run/postgresql

if [ "$REMOVE_DATA" -eq 1 ]; then
        log "Removing database data"
        for DDIR in /var/lib/postgresql /usr/local/pgsql/data; do
                [ -d "$DDIR" ] && { rm -rf "$DDIR" || die "Failed to remove $DDIR"; }
        done
else
        log "Preserving database data directories (/var/lib/postgresql, /usr/local/pgsql/data)"
fi

log "Checking remaining services"
for SVC in postgresql.service percona-postgresql.service; do
        systemctl is-active "$SVC" >/dev/null 2>&1 && die "$SVC is still running."
done

log "Purge completed successfully"
