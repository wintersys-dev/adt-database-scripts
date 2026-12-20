#!/bin/sh
#: Name:        InstallCoreSoftware.sh
#: Purpose:     This will install all software on the database. If you add new software that
#: Author:      Peter Winter
#: Date:        16/12/2026 
#: Version:     1.0
#:
#: Usage:       InstallCoreSoftware.sh [options]
#:              InstallCoreSoftware.sh [-h|--help]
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

HOME="$(cat /home/homedir.dat)"
[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
        "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
        exit 0
fi

if [ ! -d ${HOME}/logs/installation/ ]
then
        "${MKDIR}" -p ${HOME}/logs/installation/
fi

check_build_style_script="${HOME}/utilities/config/CheckBuildStyle.sh"

install_log="${HOME}/logs/installation/core_install-$(${DATE} | ${SED} 's/ //g')"
"${ECHO}" "INSTALLING BASE SOFTWARE, status of the upgrade process is located at ${install_log}" 
"${ECHO}" "THIS WILL TAKE A FEW MINUTES, PLEASE WAIT"
"${YES}" | "${DPKG}" --configure -a
DEBIAN_FRONTEND=noninteractive "${APT_GET}" update -y -qq
DEBIAN_FRONTEND=noninteractive "${APT_GET}" install -y -qq nala eatmydata apt-utils >>${install_log} 2>&1


if [ "$("${check_build_style_script}" 'FIREWALL:ufw')" = "1" ]
then
        ${HOME}/installation/InstallUFW.sh
elif [ "$("${check_build_style_script}" 'FIREWALL:iptables')" = "1" ]
then
        ${HOME}/installation/InstallIPTables.sh
fi

#DEBIAN_FRONTEND=noninteractive "${EAT_MY_DATA}" "${NALA}" install -y --no-install-recommends curl jq psmisc s3cmd rclone python3 python3-venv python3-pip >>"${install_log}" 2>&1
DEBIAN_FRONTEND=noninteractive "${EAT_MY_DATA}" "${HOME}/installation/nala_wrapper.sh" install -y --no-install-recommends curl jq psmisc s3cmd rclone python3 python3-venv python3-pip >>"${install_log}" 2>&1

"${HOME}/installation/InstallS5CMD.sh" >>"${install_log}" 2>&1
"${HOME}/services/datastore/InitialiseDatastoreSettings.sh" >>"${install_log}" 2>&1
"${HOME}/installation/InstallBaseSoftwarePackages.sh" >>"${install_log}" 2>&1 
"${HOME}/installation/InstallOptionalSoftware.sh" >>"${install_log}" 2>&1 





