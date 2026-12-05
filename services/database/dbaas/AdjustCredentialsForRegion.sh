#!/bin/sh
#: Name:        AdjustCredentialsForRegion.sh
#: Purpose:     Strips provider/role prefixes delimited by ":::" from stored DBUSERNAME and DBPASSWORD config values.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       NormaliseDBCredentials.sh
#:              NormaliseDBCredentials.sh [-h|--help]
#:              Parameters:
#:              None       Reads DBUSERNAME and DBPASSWORD from configuration, strips any "<prefix>:::" qualifier, and persists updates.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/utilities/config/StoreConfigValue.sh
#:              - External binaries: cat, echo, grep, cut
#:              Exit Codes:
#:              0          Database credentials inspected and persisted cleanly
#:              1          Missing /home/homedir.dat, missing config helpers, or credential read/write failure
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
# along with The Agile Deployment Toolkit.  If not, see <http://gnu.org>.
####################################################################################
set -e

# Resolve the server toolkit root directory from /home/homedir.dat
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

	export HOME
else
	"${ECHO}" "Application framework configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
store_config_value_script="${HOME}/utilities/config/StoreConfigValue.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

config_extractor="${extract_config_value_script}"
config_storer="${store_config_value_script}"

if [ ! -x "${config_extractor}" ] || [ ! -x "${config_storer}" ]
then
	"${ECHO}" "Error: Configuration helper scripts missing or not executable under ${HOME}/utilities/config/" >&2
	exit 1
fi

set +e
DB_U="$("${config_extractor}" 'DBUSERNAME')"
DB_P="$("${config_extractor}" 'DBPASSWORD')"
set -e

case "${DB_U}" in
	*::*)
		DB_U="${DB_U#*:::}"
		;;
esac

case "${DB_P}" in
	*::*)
		DB_P="${DB_P#*:::}"
		;;
esac

if [ -n "${DB_U}" ]
then
	"${config_storer}" 'DBUSERNAME' "${DB_U}"
fi

if [ -n "${DB_P}" ]
then
	"${config_storer}" 'DBPASSWORD' "${DB_P}"
fi

exit 0
