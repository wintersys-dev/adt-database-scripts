#!/bin/sh
#: Name:        InstallCoreSoftware.sh
#: Purpose:     This will install all software on the build machine. If you add new software that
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
[ -r "${HOME}/helpers/services/Environment.sh" ] && . "${HOME}/helpers/services/Environment.sh"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
        "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
        exit 0
fi

if [ ! -d ${BUILD_HOME}/runtime/logs ]
then
        "${MKDIR}" ${BUILD_HOME}/runtime/logs
fi

upgrade_log="${BUILD_HOME}/runtime/logs/upgrade_out-$(${DATE} | ${SED} 's/ //g')"
"${ECHO}" "INSTALLING BASE SOFTWARE, status of the upgrade process is located at ${upgrade_log}" 
"${ECHO}" "THIS WILL TAKE A FEW MINUTES, PLEASE WAIT"
"${YES}" | "${DPKG}" --configure -a
DEBIAN_FRONTEND=noninteractive "${APT_GET}" -o DPkg::Lock::Timeout=-1 install -y -qq apt-utils nala s3cmd rclone jq eatmydata python3 python3-venv python3-pip >>${upgrade_log} 2>&1
${HOME}/installation/InstallS5CMD.sh >>${upgrade_log} 2>&1
${HOME}/services/datastore/InitialiseDatastoreConfig.sh >>${upgrade_log} 2>&1 
${HOME}/installation/InstallBaseSoftwarePackages.sh >>${upgrade_log} 2>&1 &
