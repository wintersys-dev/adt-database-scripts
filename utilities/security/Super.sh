#!/bin/sh
#: Name:        Super.sh
#: Purpose:     This will enable you to assume the root user
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       Super.sh [options]
#:              Super.sh [-h|--help]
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

"${GREP}" -a SERVERUSERPASSWORD ${HOME}/runtime/database_configuration_settings.dat | "${AWK}" -F':' '{print $NF}' | "${SUDO}" -S "${ECHO}" "Going Super hold on to your hat"

"${ECHO}"
"${ECHO}"

"${ECHO}" "#####################################################################################"
"${ECHO}" "#####################ATTEMPTING TO RUN AS ROOT#######################################"
"${ECHO}" "#####################################################################################"

"${SUDO}" su

"${ECHO}"
"${ECHO}"

"${ECHO}" "#####################################################################################"
"${ECHO}" "#####################NO LONGER RUNNING AS ROOT#######################################"
"${ECHO}" "#####################################################################################"
