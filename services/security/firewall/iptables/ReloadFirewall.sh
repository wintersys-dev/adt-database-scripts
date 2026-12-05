#!/bin/sh
#: Name:        ReloadFirewall.sh
#: Purpose:     Saves and reloads netfilter-persistent iptables rules when updated and asserts FIREWALL-ACTIVE.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ReloadFirewall.sh <updated: 0|1>
#:              ReloadFirewall.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] Update flag ("1" to save and reload netfilter-persistent, "0" to verify only)
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/processing/RunServiceCommand.sh
#:              - /usr/sbin/netfilter-persistent
#:              - External binaries: cat, echo, printf, grep, cut, mkdir, touch
#:              Exit Codes:
#:              0          Netfilter state saved/reloaded cleanly and active status verified
#:              1          Missing /home/homedir.dat, invalid/missing arguments, or netfilter-persistent failure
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

run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

if [ -z "${1}" ] || { [ "${1}" != "0" ] && [ "${1}" != "1" ]; }
then
	"${ECHO}" "Usage: ${0} <updated: 0|1>" >&2
	exit 1
fi

updated="${1}"

if [ "${updated}" = "1" ]
then
	if [ ! -x /usr/sbin/netfilter-persistent ]
	then
		"${ECHO}" "Error: ${NETFILTER_PERSISTENT} not found or not executable." >&2
		exit 1
	fi

	"${NETFILTER_PERSISTENT}" save
	"${NETFILTER_PERSISTENT}" reload
	if [ "$?" -ne 0 ]
	then
		"${ECHO}" "Error: ${NETFILTER_PERSISTENT} failed to reload." >&2
		exit 1
	fi
fi

set +e
service_status="$("${run_service_command_script}" netfilter-persistent status 2>/dev/null)"
set -e

if printf '%s\n' "${service_status}" | "${GREP}" -q 'Active: active'
then
	runtime_dir="${HOME}/runtime"
	if [ ! -d "${runtime_dir}" ]
	then
		"${MKDIR}" -p "${runtime_dir}"
	fi
	"${TOUCH}" "${runtime_dir}/FIREWALL-ACTIVE"
fi

exit 0
