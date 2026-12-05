#!/bin/sh
#: Name:        InstallIPTables.sh
#: Purpose:     This script will install iptables
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallIPTables.sh [options]
#:              InstallIPTables.sh [-h|--help]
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

environment_script="${HOME}/utilities/config/Environment.sh"
extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
nala_wrapper_script="${HOME}/installation/nala_wrapper.sh"
aptitude_wrapper_script="${HOME}/installation/aptitude_wrapper.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"
install_ip_tables_script="${HOME}/runtime/installedsoftware/InstallIPTables.sh"

HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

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

manager=""
options=""
tail_options=""
if [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "apt" ]
then
	manager="${APT}"
	options="-o DPkg::Lock::Timeout=-1 -o Dpkg::Use-Pty=0 -qq -y"
elif [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "apt-get" ]
then
	manager="${APT_GET}"
	options="-o DPkg::Lock::Timeout=-1 -o Dpkg::Use-Pty=0 -qq -y"
elif [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "nala" ]
then
	manager="${nala_wrapper_script}"
	tail_options="-y"
elif [ "$("${extract_build_style_values_script}" "PACKAGEMANAGER" | ${AWK} -F':' '{print $NF}')" = "aptitude" ]
then
	manager="${aptitude_wrapper_script}"
	options="-y -o Dpkg::Options::='--force-confdef' -o Dpkg::Options::='--force-confold'"
fi

export DEBIAN_FRONTEND=noninteractive
install_command="${manager} ${options} install "

count="0"
while [ "$(${DPKG} -l | ${GREP} -E "iptables-persistent|netfilter-persistent" | ${WC} -l)" != "2" ] && [ "${count}" -lt "5" ]
do
	if [ "${manager}" != "" ]
	then
		if [ "${BUILDOS}" = "ubuntu" ]
		then
			if [ -f /usr/sbin/ufw ]
			then
				"${UFW}" disable
			fi

			eval ${install_command} iptables ${tail_options}
			"${ECHO}" iptables-persistent iptables-persistent/autosave_v4 boolean true | "${SUDO}" debconf-set-selections
			"${ECHO}" iptables-persistent iptables-persistent/autosave_v4 boolean true | "${SUDO}" debconf-set-selections
			eval ${install_command} netfilter-persistent  ${tail_options}
			eval ${install_command} iptables-persistent  ${tail_options}
		fi

		if [ "${BUILDOS}" = "debian" ]
		then
			if [ -f /usr/sbin/ufw ]
			then
				"${UFW}" disable
			fi

			eval ${install_command} iptables  ${tail_options}
			"${ECHO}" iptables-persistent iptables-persistent/autosave_v4 boolean true | "${SUDO}" debconf-set-selections
			"${ECHO}" iptables-persistent iptables-persistent/autosave_v4 boolean true | "${SUDO}" debconf-set-selections
			eval ${install_command} netfilter-persistent ${tail_options}
			eval ${install_command} iptables-persistent  ${tail_options}
		fi
	fi
	count="$((count + 1))"
done

if [ ! -x /usr/sbin/iptables ] && [ "${count}" = "5" ]
then
	"${send_email_script}" "INSTALLATION ERROR IPTABLES" "I believe that iptables hasn't installed correctly, please investigate" "ERROR"
else
	"${TOUCH}" "${install_ip_tables_script}"
fi
