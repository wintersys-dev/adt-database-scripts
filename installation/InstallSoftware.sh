#!/bin/sh
#: Name:        InstallSoftware.sh
#: Purpose:     Install core base software on the database server (with Golden Image fast-path).
#: Author:      Peter Winter
#: Date:        30/12/2026
#: Version:     2.2
#:
#: Usage:       InstallSoftware.sh [-h|--help]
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
# along with The Wintersys Agile Deployment Toolkit.  If not, see <http://gnu.org>.
###################################################################################
set -eu

if [ -r /home/homedir.dat ]
then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	if [ -r "${HOME}/utilities/config/Environment.sh" ]
	then
		. "${HOME}/utilities/config/Environment.sh"
	fi
else
	HOME="/root"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

audit_script="${HOME}/installation/AuditInstalledSoftware.sh"
on_exit() {
	if [ -x "${audit_script}" ]; then
		"${audit_script}" >/dev/null 2>&1 || true
	fi
}
trap on_exit EXIT

if [ -r /etc/wintersys-installedsoftware.manifest ]; then
	"${MKDIR:-mkdir}" -p "${HOME}/runtime/installedsoftware"
	while IFS= read -r MARKER_NAME || [ -n "${MARKER_NAME}" ]; do
		[ -n "${MARKER_NAME}" ] && "${TOUCH:-touch}" "${HOME}/runtime/installedsoftware/${MARKER_NAME}"
	done < /etc/wintersys-installedsoftware.manifest
fi

if [ ! -d "${HOME}/logs/installation" ]
then
	"${MKDIR:-mkdir}" -p "${HOME}/logs/installation"
fi

check_build_style_script="${HOME}/utilities/config/CheckBuildStyle.sh"
nala_wrapper="${HOME}/installation/nala_wrapper.sh"
install_log="${HOME}/logs/installation/core_install-$("${DATE:-date}" +%Y%m%d%H%M%S).log"
install_log_optional="${HOME}/logs/installation/optional_install-$("${DATE:-date}" +%Y%m%d%H%M%S).log"

if [ -f /etc/wintersys-golden-image ]; then
	"${PRINTF:-printf}" "GOLDEN IMAGE DETECTED (/etc/wintersys-golden-image): Fast-tracking base software setup (%s)\n" "${install_log}"
	"${HOME}/services/datastore/InitialiseDatastoreSettings.sh" >>"${install_log}" 2>&1
	"${HOME}/installation/InstallOptionalSoftware.sh" >>"${install_log_optional}" 2>&1
	exit 0
fi

"${PRINTF:-printf}" "INSTALLING BASE SOFTWARE, status of the upgrade process is located at %s\n" "${install_log}"
"${PRINTF:-printf}" "THIS WILL TAKE A FEW MINUTES, PLEASE WAIT\n"

"${nala_wrapper}" update >>"${install_log}" 2>&1
"${nala_wrapper}" install -y nala eatmydata apt-utils >>"${install_log}" 2>&1

if [ "$("${check_build_style_script}" 'FIREWALL:ufw')" = "1" ]
then
	"${HOME}/installation/InstallUFW.sh" >>"${install_log}" 2>&1
elif [ "$("${check_build_style_script}" 'FIREWALL:iptables')" = "1" ]
then
	"${HOME}/installation/InstallIPTables.sh" >>"${install_log}" 2>&1
fi

"${nala_wrapper}" install -y --no-install-recommends curl jq psmisc s3cmd rclone python3 python3-venv python3-pip >>"${install_log}" 2>&1

"${HOME}/installation/InstallS5CMD.sh" >>"${install_log}" 2>&1
"${HOME}/services/datastore/InitialiseDatastoreSettings.sh" >>"${install_log}" 2>&1
"${HOME}/installation/InstallBaseSoftwarePackages.sh" >>"${install_log}" 2>&1
"${HOME}/installation/InstallOptionalSoftware.sh" >>"${install_log_optional}" 2>&1

