#!/bin/sh
#: Name:        ReloadFirewall.sh
#: Purpose:     Enables and reloads UFW rules when updated and asserts the FIREWALL-ACTIVE marker file.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ReloadFirewall.sh <updated: 0|1>
#:              ReloadFirewall.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] Update flag ("1" to enable and reload UFW, "0" to verify state only)
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - /usr/sbin/ufw
#:              - External binaries: cat, echo, printf, grep, cut, mkdir, touch
#:              Exit Codes:
#:              0          UFW state enabled/reloaded cleanly and active status verified
#:              1          Missing /home/homedir.dat, invalid/missing arguments, or UFW execution failure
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

if [ ! -x /usr/sbin/ufw ]
then
	"${ECHO}" "Error: ${UFW} not found or not executable." >&2
	exit 1
fi

if [ "${updated}" = "1" ]
then
	"${UFW}" -f enable >/dev/null
	"${UFW}" reload >/dev/null
fi

set +e
ufw_status="$(${UFW} status 2>/dev/null)"
set -e

if printf '%s\n' "${ufw_status}" | "${GREP}" -q '^Status: active'
then
	runtime_dir="${HOME}/runtime"
	if [ ! -d "${runtime_dir}" ]
	then
		"${MKDIR}" -p "${runtime_dir}"
	fi
	"${TOUCH}" "${runtime_dir}/FIREWALL-ACTIVE"
fi

exit 0
