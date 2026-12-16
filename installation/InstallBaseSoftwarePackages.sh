#!/bin/sh
#: Name:        InstallBaseSoftwarePackages.sh
#: Purpose:     Copies the base software package manifest into the active configuration directory and installs all listed packages in a single batch via nala_wrapper.sh.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallBaseSoftwarePackages.sh [-h|--help]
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

BUILD_HOME="$(cat /home/buildhome.dat)"
[ -r "${BUILD_HOME}/helpers/services/Environment.sh" ] && . "${BUILD_HOME}/helpers/services/Environment.sh"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

log_status_messages_script="${BUILD_HOME}/helpers/services/LogStatusMessages.sh"

status () {
        "${log_status_messages_script}" "${1}"
}

if [ -f ${BUILD_HOME}/installation/software_packages.dat ]
then
	/bin/cp ${BUILD_HOME}/installation/software_packages.dat ${BUILD_HOME}/configuration
else
	status "Failed to obtain base software package list"
	exit 1
fi
 
all_packages=""

while IFS= read -r line || [ -n "${line}" ]
do
        # Strip inline/full comments and trim leading/trailing whitespace
        packages="$("${PRINTF}" "%s" "${line}" | "${SED}" 's/#.*//; s/^[[:space:]]*//; s/[[:space:]]*$//')"

        if [ -n "${packages}" ]
        then
                all_packages="${all_packages} ${packages}"
        fi
done < "${BUILD_HOME}/configuration/software-packages.dat"

if [ -n "${all_packages}" ]
then
        "${BUILD_HOME}/installation/nala_wrapper.sh" install ${all_packages} -y --no-install-recommends
fi
