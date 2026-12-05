#!/bin/sh
#: Name:        aptitude_wrapper.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (aptitude_wrapper.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       aptitude_wrapper.sh [options]
#:              aptitude_wrapper.sh [-h|--help]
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

set -x

while [ "$(${FUSER} /var/lib/dpkg/lock-frontend)" != "" ]
do
	echo "Waiting for another package manager process to complete..."
	sleep 5
done

"${DPKG}" --configure -a
command="${APTITUDE} $@"

success="0"
count="0"

while [ "${success}" = "0" ] && [ "${count}" -lt "5" ]
do
	eval "${command}"
	if [ "$?" = "0" ]
	then
		success="1"
	else
		count="$((count + 1))"
		"${SLEEP}" 5
	fi
done

if [ "${count}" = "5" ]
then
	"${ECHO}" "command: ${command} failed"
fi
