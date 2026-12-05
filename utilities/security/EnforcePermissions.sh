#!/bin/sh
#: Name:        EnforcePermissions.sh
#: Purpose:     If you have an file permissions or owner settings that need to be
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       EnforcePermissions.sh [options]
#:              EnforcePermissions.sh [-h|--help]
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

environment_script="${HOME}/utilities/config/Environment.sh"

HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

"${CHMOD}" 755 ${HOME}
"${CHMOD}" -R 644 ${HOME}/utilities
SERVER_USER="$(${LS} -d /home/X*X | ${AWK} -F'/' '{print $NF}')"

"${FIND}" ${HOME} -type d -exec chmod 755 {} \;
"${FIND}" ${HOME} -type f -exec chmod 750 {} \;
"${FIND}" ${HOME} -type d -exec chown ${SERVER_USER}:root {} \;
"${FIND}" ${HOME} -type f -exec chown ${SERVER_USER}:root {} \;
"${CHMOD}" 700 ${HOME}/.ssh
"${CHMOD}" 600 ${HOME}/.ssh/authorized_keys
"${CHMOD}" 600 ${HOME}/.ssh/id_*
"${CHMOD}" 644 ${HOME}/.ssh/id_*pub

if [ -f ${HOME}/.bashrc ]
then
	"${CHMOD}" 644 ${HOME}/.bashrc
	"${CHOWN}" ${SERVER_USER}:root ${HOME}/.bashrc
fi

if [ -f ${HOME}/.ssh/database_configuration_settings.dat.gz ]
then
	"${CHOWN}" root:root ${HOME}/.ssh/database_configuration_settings.dat.gz
	"${CHMOD}" 660 ${HOME}/.ssh/database_configuration_settings.dat.gz
fi

if [ -f ${HOME}/.ssh/database_configuration_settings.dat ]
then
	"${CHOWN}" root:root ${HOME}/.ssh/database_configuration_settings.dat
	"${CHMOD}" 660 ${HOME}/.ssh/database_configuration_settings.dat
fi

if [ -f ${HOME}/.ssh/software.dat.gz ]
then
	"${CHOWN}" root:root ${HOME}/.ssh/software.dat.gz
	"${CHMOD}" 660 ${HOME}/.ssh/software.dat.gz
fi

if [ -f ${HOME}/.ssh/software.dat ]
then
	"${CHOWN}" root:root ${HOME}/.ssh/software.dat
	"${CHMOD}" 660 ${HOME}/.ssh/software.dat
fi

#If you want to harden the security of your system you  can change the ownerships of these files to root but you won't be able
#to "get rooted" using ${HOME}/super/Super.sh

if [ -f ${HOME}/runtime/database_configuration_settings.dat ]
then
	# /bin/chown root:root ${HOME}/runtime/database_configuration_settings.dat
	"${CHMOD}" 660 ${HOME}/runtime/database_configuration_settings.dat
fi

if [ -f ${HOME}/runtime/software.dat ]
then
	#/bin/chown root:root ${HOME}/runtime/software.dat
	"${CHMOD}" 660 ${HOME}/runtime/software.dat
fi
