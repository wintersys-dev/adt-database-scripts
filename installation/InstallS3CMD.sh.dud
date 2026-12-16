#!/bin/sh
#: Name:        InstallS3CMD.sh
#: Purpose:     Install the s3cmd tool for manipulating the Datastores
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallS3CMD.sh [options]
#:              InstallS3CMD.sh [-h|--help]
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
nala_wrapper_script="${HOME}/installation/nala_wrapper.sh"
aptitude_wrapper_script="${HOME}/installation/aptitude_wrapper.sh"
check_build_style_script="${HOME}/utilities/config/CheckBuildStyle.sh"
clone_repository_script="${HOME}/services/git/CloneRepository.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"
install_s3_cmd_script="${HOME}/runtime/installedsoftware/InstallS3CMD.sh"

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
while [ ! -f /usr/bin/s3cmd ] && [ "${count}" -lt "5" ]
do
	if [ "${manager}" != "" ]
	then
		if [ "${BUILDOS}" = "ubuntu" ]
		then
			if [ "$("${check_build_style_script}" 'DATASTORETOOL:s3cmd:repo')" = "1" ]
			then
				eval ${install_command} s3cmd ${tail_options}
			elif [ "$("${check_build_style_script}" 'DATASTORETOOL:s3cmd:source')" = "1" ]
			then
				eval ${install_command} python3 python3-dateutil ${tail_options}
				"${LN}" -s "${PYTHON3}" "${PYTHON}"
				cd /opt
				"${clone_repository_script}" "s3tools" "master" "/opt" "github" "s3cmd"
				"${CP}" /opt/s3cmd/s3cmd "${S3CMD}"
				"${CP}" -r /opt/s3cmd/S3 /usr/bin/
				"${RM}" -r /opt/s3tools
				cd ${cwd}
			fi
		fi

		if [ "${BUILDOS}" = "debian" ]
		then
			if [ "$("${check_build_style_script}" 'DATASTORETOOL:s3cmd:repo')" = "1" ]
			then
				eval ${install_command} s3cmd ${tail_options}
			elif [ "$("${check_build_style_script}" 'DATASTORETOOL:s3cmd:source')" = "1" ]
			then
				eval ${install_command} python3 python3-dateutil ${tail_options}
				"${LN}" -s "${PYTHON3}" "${PYTHON}"
				cd /opt
				"${clone_repository_script}" "s3tools" "master" "/opt" "github" "s3cmd"
				"${CP}" /opt/s3cmd/s3cmd "${S3CMD}"
				"${CP}" -r /opt/s3cmd/S3 /usr/bin/
				"${RM}" -r /opt/s3tools
				cd ${cwd}
			fi
		fi
	fi
	count="$((count + 1))"
done

if [ -f ${HOME}/.s3cfg ]
then
	"${CP}" ${HOME}/.s3cfg /root
fi

if [ ! -x /usr/bin/s3cmd ] && [ "${count}" = "5" ]
then
	"${send_email_script}" "INSTALLATION ERROR S3CMD" "I believe that s3cmd hasn't installed correctly, please investigate" "ERROR"
else
	"${TOUCH}" "${install_s3_cmd_script}"
fi
