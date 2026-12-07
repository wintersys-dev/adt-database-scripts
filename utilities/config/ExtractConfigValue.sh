#!/bin/sh
#: Name:        ExtractConfigValue.sh
#: Purpose:     This script will extract a particular configuration value being set for this
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ExtractConfigValue.sh [options]
#:              ExtractConfigValue.sh [-h|--help]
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
############################################################################
set -e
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

export HOME="$(cat /home/homedir.dat)"

if [ "${1}" != "" ]
then
	delimiters="$("${GREP}" -a "^${1}:" "${HOME}/runtime/database_configuration_settings.dat" | "${GREP}" -o ':' | "${GREP}" -c ':' || true)"

	if [ "${delimiters:-0}" -gt 1 ]
	then
		"${GREP}" -a "^${1}:" ${HOME}/runtime/database_configuration_settings.dat | "${CUT}" -d ":" -f2-  | "${SED}" '/^$/d'  | "${HEAD}" -1
	else
		"${GREP}" -a "^${1}:" ${HOME}/runtime/database_configuration_settings.dat | "${AWK}" -F':' '{print $NF}'  | "${SED}" '/^$/d'  | "${HEAD}" -1
    fi
fi

