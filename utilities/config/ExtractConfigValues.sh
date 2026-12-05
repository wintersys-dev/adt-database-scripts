#!/bin/sh
#: Name:        ExtractConfigValues.sh
#: Purpose:     This script will extract particular configuration values that have been set for this
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ExtractConfigValues.sh [options]
#:              ExtractConfigValues.sh [-h|--help]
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

if [ "${1}" != "" ] && [ "${2}" = "stripped" ]
then
	"${GREP}" -a "^${1}:" ${HOME}/runtime/database_configuration_settings.dat | "${AWK}" -F':' '{$1=""; print $0}' | "${SED}" -e 's/^ //g' -e 's/ $//g' -e '/^$/d'
elif [ "${1}" != "" ] && [ "${2}" != "stripped" ]
then
	"${GREP}" -a "^${1}:" ${HOME}/runtime/database_configuration_settings.dat  | "${SED}" '/^$/d'
fi
