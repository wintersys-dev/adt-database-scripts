#!/bin/sh
#: Name:        ShutdownThisMachine.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (ShutdownThisMachine.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ShutdownThisMachine.sh [options]
#:              ShutdownThisMachine.sh [-h|--help]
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
get_public_ip_script="${HOME}/utilities/processing/GetPublicIP.sh"
backup_script="${HOME}/application/backup/Backup.sh"

HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

"${ECHO}" ""
"${ECHO}" "###########################################################################################"
"${ECHO}" "Shutting down a machine with IP ADDRESS: $("${get_public_ip_script}")"
"${ECHO}" "###########################################################################################"
"${ECHO}" ""

"${ECHO}" "Please wait whilst I perform a backup of your database"
"${backup_script}" "shutdown"

if [ "${1}" = "halt" ]
then
	"${SHUTDOWN}" -h now
elif [ "${1}" = "reboot" ]
then
	"${SHUTDOWN}" -r now
fi
