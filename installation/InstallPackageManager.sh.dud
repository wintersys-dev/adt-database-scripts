#!/bin/sh
#: Name:        InstallPackageManager.sh
#: Purpose:     This script will perform a package manager installation
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallPackageManager.sh [options]
#:              InstallPackageManager.sh [-h|--help]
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

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
install_nala_script="${HOME}/installation/InstallNala.sh"
install_aptitude_script="${HOME}/installation/InstallAptitude.sh"

if [ "${1}" != "" ]
then
	buildos="${1}"
fi

if [ "${buildos}" = "" ]
then
	BUILDOS="$("${extract_config_value_script}" 'BUILDOS')"
else
	BUILDOS="${buildos}"
fi

CLOUDHOST="$("${extract_config_value_script}" 'CLOUDHOST')"

if [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "apt" ]
then
	if [ "${BUILDOS}" = "ubuntu" ]
	then
		"${YES}" | "${DPKG}" --configure -a
		DEBIAN_FRONTEND=noninteractive "${APT_GET}" -o DPkg::Lock::Timeout=-1 install -y -qq apt-utils
	fi

	if [ "${BUILDOS}" = "debian" ]
	then
		"${YES}" | "${DPKG}" --configure -a
		DEBIAN_FRONTEND=noninteractive "${APT_GET}" -o DPkg::Lock::Timeout=-1 install -y -qq apt-utils
	fi
fi

if [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "apt-get" ]
then
	if [ "${BUILDOS}" = "ubuntu" ]
	then
		"${YES}" | "${DPKG}" --configure -a
		DEBIAN_FRONTEND=noninteractive "${APT_GET}" -o DPkg::Lock::Timeout=-1 install -y -qq apt-utils
	fi

	if [ "${BUILDOS}" = "debian" ]
	then
		"${YES}" | "${DPKG}" --configure -a
		DEBIAN_FRONTEND=noninteractive "${APT_GET}" -o DPkg::Lock::Timeout=-1 install -y -qq apt-utils
	fi
fi

if [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "nala" ]
then
	if [ "${BUILDOS}" = "ubuntu" ]
	then
		"${install_nala_script}" ${BUILDOS}
	fi

	if [ "${BUILDOS}" = "debian" ]
	then
		"${install_nala_script}" ${BUILDOS}
	fi
fi

if [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "aptitude" ]
then
	if [ "${BUILDOS}" = "ubuntu" ]
	then
		"${install_aptitude_script}" ${BUILDOS}
	fi

	if [ "${BUILDOS}" = "debian" ]
	then
		"${install_aptitude_script}" ${BUILDOS}
	fi
fi
