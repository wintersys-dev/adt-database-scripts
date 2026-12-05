#!/bin/sh
#: Name:        InstallFirewall.sh
#: Purpose:     This script will  install firewall
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallFirewall.sh [options]
#:              InstallFirewall.sh [-h|--help]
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

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
environment_script="${HOME}/utilities/config/Environment.sh"
extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
install_ufw_script="${HOME}/installation/InstallUFW.sh"
install_ip_tables_script="${HOME}/installation/InstallIPTables.sh"
install_fail2_ban_script="${HOME}/installation/InstallFail2Ban.sh"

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

HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

firewall=""
if [ "$("${extract_build_style_values_script}" "FIREWALL" | ${AWK} -F':' '{print $2}')" = "ufw" ]
then
	firewall="ufw"
elif [ "$("${extract_build_style_values_script}" "FIREWALL" | ${AWK} -F':' '{print $2}')" = "iptables" ]
then
	firewall="iptables"
fi

if [ "${firewall}" = "ufw" ]
then
	"${install_ufw_script}" ${BUILDOS}
fi

if [ "${firewall}" = "iptables" ]
then
	"${install_ip_tables_script}" ${BUILDOS}
fi

"${install_fail2_ban_script}" ${BUILDOS}
