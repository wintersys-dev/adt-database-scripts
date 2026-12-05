#!/bin/sh
#: Name:        MonitorCron.sh
#: Purpose:     This will monitor whether cron is loading and loadable or not
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       MonitorCron.sh [options]
#:              MonitorCron.sh [-h|--help]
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

send_email_script="${HOME}/services/email/SendEmail.sh"
shutdown_this_database_script="${HOME}/utilities/housekeeping/ShutdownThisDatabase.sh"

"${CRONTAB}" -l >/dev/null

if [ "$?" != "0" ]
then
	"${send_email_script}" "CRON COULD NOT BE LOADED" "Something must br wrong, cron is not loading which is a big problem I will reboot" "ERROR"
	"${shutdown_this_database_script}" "reboot"
fi
