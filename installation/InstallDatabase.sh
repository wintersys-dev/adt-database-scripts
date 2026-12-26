#!/bin/sh
#: Name:        InstallDatabase.sh
#: Purpose:     Wintersys Agile Deployment Toolkit database installation orchestrator.
#: Author:      Peter Winter
#: Date:        26/12/2026
#: Version:     1.0
#:
#: Usage:       InstallDatabase.sh [--client-only]
#:              InstallDatabase.sh [-h|--help]
###################################################################################
# License Agreement:
# This file is part of The Wintersys Agile Deployment Toolkit.
# The Agile Deployment Toolkit is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
# The Agile Deployment Toolkit is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# You should have received a copy of the GNU General Public License
# along with The Wintersys Agile Deployment Toolkit.  If not, see <http://gnu.org>.
############################################################################
set -eu

if [ -r /home/homedir.dat ]
then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
elif [ -r /home/buildhome.dat ]
then
	HOME="$("${CAT:-cat}" /home/buildhome.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
else
	HOME="/root"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

CLIENT_MODE=0
[ "${1:-}" = "--client-only" ] && CLIENT_MODE=1

check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
install_database_script="${HOME}/runtime/installedsoftware/InstallDatabase.sh"
initialise_database_script="${HOME}/services/database/InitialiseDatabase.sh"
install_application_db_script="${HOME}/application/InstallApplicationDB.sh"

run_database_installer() {
	DB_CONF="$1"
	FORCE_CLIENT="$2"
	[ -r "${DB_CONF}" ] || { "${PRINTF:-printf}" "ERROR: Missing database config: %s\n" "${DB_CONF}" >&2; exit 1; }

	INSTALL_CMD="$("${GREP:-grep}" -v '^[[:space:]]*#' "${DB_CONF}" | "${GREP:-grep}" -v '^[[:space:]]*$' | "${HEAD:-head}" -n 1)"
	[ -n "${INSTALL_CMD}" ] || { "${PRINTF:-printf}" "ERROR: No active command found in %s\n" "${DB_CONF}" >&2; exit 1; }

	EXPANDED_CMD="$("${PRINTF:-printf}" '%s' "${INSTALL_CMD}" | "${SED:-sed}" "s|\${HOME}|${HOME}|g; s|\$HOME|${HOME}|g")"

	if [ "${FORCE_CLIENT}" -eq 1 ]; then
		case " ${EXPANDED_CMD} " in
			*" --client-only "*) ;;
			*) EXPANDED_CMD="${EXPANDED_CMD} --client-only" ;;
		esac
		# shellcheck disable=SC2086
		${EXPANDED_CMD}
		return 0
	fi

	DB_PORT="$("${extract_config_value_script}" 'DBPORT' 2>/dev/null || true)"
	DB_BIND_ADDRESS="$("${extract_config_value_script}" 'DBPRIVATEIP' 2>/dev/null || true)"

	EXTRA_ARGS=""
	if [ -n "${DB_PORT}" ]; then
		case " ${EXPANDED_CMD} " in *" --port "*) ;; *) EXTRA_ARGS="${EXTRA_ARGS} --port ${DB_PORT}" ;; esac
	fi
	if [ -n "${DB_BIND_ADDRESS}" ]; then
		case " ${EXPANDED_CMD} " in *" --bind-address "*) ;; *) EXTRA_ARGS="${EXTRA_ARGS} --bind-address ${DB_BIND_ADDRESS}" ;; esac
	fi

	# shellcheck disable=SC2086
	${EXPANDED_CMD} ${EXTRA_ARGS}
}

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS || true)" = "1" ]
then
	CLIENT_MODE=1
fi

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria || true)" = "1" ]
then
	run_database_installer "${HOME}/installation/mariadb/database.conf" "${CLIENT_MODE}"
elif [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL || true)" = "1" ]
then
	run_database_installer "${HOME}/installation/mysql/database.conf" "${CLIENT_MODE}"
elif [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Postgres || true)" = "1" ]
then
	run_database_installer "${HOME}/installation/postgresql/database.conf" "${CLIENT_MODE}"
else
	"${PRINTF:-printf}" "No database engine selected; skipping database installation.\n"
fi

"${initialise_database_script}"
"${install_application_db_script}"

"${MKDIR:-mkdir}" -p "$("${DIRNAME:-dirname}" "${install_database_script}")"
"${TOUCH:-touch}" "${install_database_script}"

"${TOUCH:-/usr/bin/touch}" "${HOME}/runtime/DATABASE_SERVER_INSTALLED"

