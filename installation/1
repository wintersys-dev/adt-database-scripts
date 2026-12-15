#!/bin/sh
#: Name:        InstallMySQLServer.sh
#: Purpose:     This  will install the mysql server. 
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallMySQLServer.sh [options]
#:              InstallMySQLServer.sh [-h|--help]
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
send_email_script="${HOME}/services/email/SendEmail.sh"
install_my_sql_server_script="${HOME}/runtime/installedsoftware/InstallMySQLServer.sh"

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

BUILDOS_VERSION="$("${extract_config_value_script}" 'BUILDOSVERSION')"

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
update_command="${manager} ${options} update "

count="0"
while [ ! -f ${MYSQL} ] && [ "${count}" -lt "5" ]
do
        if [ "${manager}" != "" ]
        then
                if [ "${BUILDOS}" = "ubuntu" ]
                then
                        # Update package information
                        ${update_command} || exit 1

                        # Install latest MySQL Server
                        ${install_command} mysql-server ${tail_options} || exit 1

                        # Verify installation
                        ${MYSQL} --version

                        # Check service status
                        ${HOME}/utilities/processing/RunServiceCommand.sh mysql status
                fi

                if [ "${BUILDOS}" = "debian" ]
                then
                    # MySQL version to install
                    # Use "latest" or specify a version, e.g. "8.4.13.1"
                    MYSQL_VERSION="latest"

                    # Update package information    
                    ${update_command} || exit 1

                    # Find available MySQL versions
                    AVAILABLE_VERSIONS="$(${APT_CACHE} madison mysql-server)"

                    if [ -z "${AVAILABLE_VERSIONS}" ]
                    then
                        ${ECHO} "ERROR: MySQL repository is not configured or no packages are available."
                        exit 1
                    fi

                    # Install latest or specific MySQL version
                    if [ "${MYSQL_VERSION}" = "latest" ]
                    then
                        ${install_command} mysql-server ${tail_options} || exit 1
                    else
                        AVAILABLE_VERSION="$("${PRINTF}" '%s\n' "${AVAILABLE_VERSIONS}" | ${AWK} -v version="${MYSQL_VERSION}" ' $3 == version || index($3, version "-") == 1 {
                            print $3
                            exit
                            }
                            '
                            )"

                        if [ -z "${AVAILABLE_VERSION}" ]
                        then
                            ${ECHO} "ERROR: MySQL version ${MYSQL_VERSION} is not available."
                            ${ECHO} "Available versions:"
                            ${PRINTF} '%s\n' "${AVAILABLE_VERSIONS}"
                            exit 1
                        fi
                        ${install_command} "mysql-server=${AVAILABLE_VERSION}" ${tail_options} || exit 1

                    fi

                    # Verify installation
                    ${MYSQL} --version || exit 1

                    # Check service status
                    ${HOME}/utilities/processing/RunServiceCommand.sh mysql status

                fi
        fi

        count="$((count + 1))"
done

if [ ! -x ${MYSQL} ] && [ "${count}" = "5" ]
then
        "${send_email_script}" "INSTALLATION ERROR MYSQL" "I believe that mysql server hasn't installed correctly, please investigate" "ERROR"
else
        "${TOUCH}" "${install_my_sql_server_script}"
fi


