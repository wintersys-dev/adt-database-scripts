#!/bin/sh
#: Name:        PurgePostgres.sh
#: Purpose:     Completely removes PostgreSQL (nala packages, source builds, and data if --purge-data)
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     1.0
set -eu
umask 022

if [ -r /home/homedir.dat ]; then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
elif [ -r /home/buildhome.dat ]; then
	HOME="$("${CAT:-cat}" /home/buildhome.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
else
	HOME="/root"
fi

RUN_SERVICE_COMMAND="${RUN_SERVICE_COMMAND:-${HOME}/utilities/processing/RunServiceCommand.sh}"
NALA_WRAPPER="${NALA_WRAPPER:-${HOME}/installation/nala_wrapper.sh}"

FORCE=0
PURGE_DATA=0

while [ "$#" -gt 0 ]; do
	case "$1" in
		-y|--yes)     FORCE=1; shift ;;
		--purge-data) PURGE_DATA=1; shift ;;
		-h|--help)    "${PRINTF:-printf}" "Usage: %s [--yes] [--purge-data]\n" "$0"; exit 0 ;;
		*)            "${PRINTF:-printf}" "ERROR: Unknown argument: %s\n" "$1" >&2; exit 1 ;;
	esac
done

[ "$("${ID:-id}" -u)" -eq 0 ] || { "${PRINTF:-printf}" "ERROR: Run as root.\n" >&2; exit 1; }

if [ "${FORCE}" -eq 0 ]; then
	"${PRINTF:-printf}" "This will stop and remove PostgreSQL binaries and /etc/postgresql configs. Continue? [y/N]: "
	read -r CONFIRM
	case "${CONFIRM}" in y|Y|yes|YES) ;; *) "${PRINTF:-printf}" "Aborted.\n"; exit 0 ;; esac
fi

if [ -x "${RUN_SERVICE_COMMAND}" ]; then
	"${RUN_SERVICE_COMMAND}" postgresql stop >/dev/null 2>&1 || true
	"${RUN_SERVICE_COMMAND}" postgresql disable >/dev/null 2>&1 || true
else
	"${SYSTEMCTL:-systemctl}" stop postgresql >/dev/null 2>&1 || true
	"${SYSTEMCTL:-systemctl}" disable postgresql >/dev/null 2>&1 || true
fi

PKGS="$(dpkg-query -W -f='${Package}\n' 'postgresql*' 2>/dev/null || true)"
if [ -n "${PKGS}" ]; then
	if [ -x "${NALA_WRAPPER}" ]; then
		DEBIAN_FRONTEND=noninteractive "${NALA_WRAPPER}" purge -y ${PKGS} || true
		DEBIAN_FRONTEND=noninteractive "${NALA_WRAPPER}" autoremove -y || true
	else
		DEBIAN_FRONTEND=noninteractive apt-get purge -y ${PKGS} || true
	fi
fi

"${RM:-rm}" -rf /opt/postgresql /etc/postgresql /var/run/postgresql /var/log/postgresql /etc/ld.so.conf.d/postgresql.conf
"${RM:-rm}" -f /etc/systemd/system/postgresql.service /etc/apt/sources.list.d/pgdg.sources /etc/apt/keyrings/postgresql-keyring.gpg
ldconfig >/dev/null 2>&1 || true
"${SYSTEMCTL:-systemctl}" daemon-reload >/dev/null 2>&1 || true

for BIN in /usr/bin/psql /usr/bin/pg_dump /usr/bin/pg_dumpall /usr/bin/pg_restore /usr/bin/pg_isready /usr/bin/pg_ctl /usr/bin/postgres /usr/bin/initdb; do
	[ -L "${BIN}" ] || [ -f "${BIN}" ] && "${RM:-rm}" -f "${BIN}"
done

if [ "${PURGE_DATA}" -eq 1 ]; then
	"${RM:-rm}" -rf /var/lib/postgresql
fi

"${PRINTF:-printf}" "PostgreSQL removed cleanly.\n"

