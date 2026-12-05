#!/bin/sh
#: Name:        LoadMonitoring.sh
#: Purpose:     This will record the load on your servers for you to be able to review at your leisure
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       LoadMonitoring.sh [options]
#:              LoadMonitoring.sh [-h|--help]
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
get_public_ip_script="${HOME}/utilities/processing/GetPublicIP.sh"

if [ "${1}" = "reboot" ]
then
	if [ -f ${HOME}/runtime/ATOP_RUNNING ]
	then
		"${RM}" ${HOME}/runtime/ATOP_RUNNING
	fi
fi

if [ -d ${HOME}/logs/atoplogrecords ]
then
	"${FIND}" ${HOME}/logs/atoplogrecords -type f -mtime +7 -delete
fi

if [ -f  ${HOME}/runtime/ATOP_RUNNING ]
then
	exit
fi

if [ -f /usr/bin/atopsar ]
then
	if [ ! -d ${HOME}/logs/atoplogrecords ]
	then
		"${MKDIR}" -p ${HOME}/logs/atoplogrecords
	fi

	LOG_FILE="atop_out_$(${DATE} | ${SED} 's/ //g')"
	exec 1>>${HOME}/logs/atoplogrecords/${LOG_FILE}

	"${TOUCH}" ${HOME}/runtime/ATOP_RUNNING
	"${ATOPSAR}" -c 10 360

	total_records="$(${TAIL} -n +7 ${HOME}/logs/atoplogrecords/${LOG_FILE} | ${WC} -l)"
	idle_values="$(${AWK} '{print $NF}' ${HOME}/logs/atoplogrecords/${LOG_FILE})"
	no_low_values="0"

	for value in ${idle_values}
	do
		if [ "${value}" -eq "${value}" ] 2>/dev/null
		then
			if [ "${value}" -le "10" ]
			then
				no_low_values="$((no_low_values + 1))"
			fi
		fi
	done

	percentage_low_values=$("${AWK}" -v values=${no_low_values} -v total=${total_records} 'BEGIN { printf "%.0f\n", 100 * values / total }')

	if [ "${percentage_low_values}" -gt "25" ]
	then
		"${send_email_script}" "HIGH PERCENTAGE LOAD" "More than a quarter of samples had more than 90% load over the past hour on machine with IP address $("${get_public_ip_script}")" "ERROR"
	fi
	"${RM}" ${HOME}/runtime/ATOP_RUNNING
fi
