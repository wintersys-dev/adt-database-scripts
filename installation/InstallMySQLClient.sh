#!/bin/sh
#: Name:        InstallMySQLClient.sh
#: Purpose:     This  will install the mysql client.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallMySQLClient.sh [options]
#:              InstallMySQLClient.sh [-h|--help]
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
install_my_sql_client_script="${HOME}/runtime/installedsoftware/InstallMySQLClient.sh"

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
while [ ! -f /usr/bin/mysql ] && [ "${count}" -lt "5" ]
do
        if [ "${manager}" != "" ]
        then
                if [ "${BUILDOS}" = "ubuntu" ]
                then
                        minor_version="$("${extract_build_style_values_script}" "MYSQL" | ${AWK} -F':' '{print $NF}')"
                        major_version="$(${ECHO} ${minor_version} | ${CUT} -d '.' -f 1,2)"

                        ${install_command} libaio1t64 libmecab2 libnuma1 psmisc ${tail_options}

                        "${WGET}" https://dev.mysql.com/get/downloads/mysql-${major_version}/mysql-server_${minor_version}-1ubuntu${BUILDOS_VERSION}_amd64.deb-bundle.tar

                        # Extract MySQL packages.
                        "${TAR}" -xf "./mysql-server_${minor_version}-1ubuntu${BUILDOS_VERSION}_amd64.deb-bundle.tar" -C /opt

                        "${RM}" "./mysql-server_${minor_version}-1ubuntu${BUILDOS_VERSION}_amd64.deb-bundle.tar"

                        # Unpack MySQL client packages and their required server-core dependency.
                        "${DPKG}" --unpack /opt/mysql-common_*.deb /opt/mysql-community-server-core_*.deb /opt/mysql-community-client-plugins_*.deb /opt/mysql-community-client-core_*.deb /opt/mysql-community-client_*.deb

                        # Resolve and configure package dependencies using Nala.
                        if ! ${install_command} --fix-broken ${tail_options}
                        then
                                "${ECHO}" "ERROR: Failed to resolve MySQL dependencies."
                                exit 1
                        fi

                        # Verify package configuration.
                        if ! "${DPKG}" --configure -a
                        then
                                "${ECHO}" "ERROR: Failed to configure MySQL packages."
                                exit 1
                        fi

                        # Remove downloaded installation packages.
                        "${RM}" /opt/*mysql*

                fi

                if [ "${BUILDOS}" = "debian" ]
                then

                        minor_version="$("${extract_build_style_values_script}" "MYSQL" | ${AWK} -F':' '{print $NF}')"
                        major_version="$(${ECHO} "${minor_version}" | ${CUT} -d '.' -f 1,2)"

                        if [ "${minor_version}" = "default" ]
                        then
                                minor_version="9.7.0"
                                major_version="9.7"
                        fi

                        # Install system dependencies.
                        ${install_command} libaio1t64 libmecab2 libnuma1 psmisc ${tail_options}

                        # Download MySQL packages.
                        "${WGET}" "https://dev.mysql.com/get/downloads/mysql-${major_version}/mysql-server_${minor_version}-1debian${BUILDOS_VERSION}_amd64.deb-bundle.tar"

                        # Extract MySQL packages.
                        "${TAR}" -xf "./mysql-server_${minor_version}-1debian${BUILDOS_VERSION}_amd64.deb-bundle.tar" -C /opt

                        "${RM}" "./mysql-server_${minor_version}-1debian${BUILDOS_VERSION}_amd64.deb-bundle.tar"

                        # Unpack MySQL client packages and their required server-core dependency.
                        "${DPKG}" --unpack /opt/mysql-common_*.deb /opt/mysql-community-server-core_*.deb /opt/mysql-community-client-plugins_*.deb /opt/mysql-community-client-core_*.deb /opt/mysql-community-client_*.deb

                        # Resolve and configure package dependencies using Nala.
                        if ! ${install_command} --fix-broken ${tail_options}
                        then
                                "${ECHO}" "ERROR: Failed to resolve MySQL dependencies."
                                exit 1
                        fi

                        # Verify package configuration.
                        if ! "${DPKG}" --configure -a
                        then
                                "${ECHO}" "ERROR: Failed to configure MySQL packages."
                                exit 1
                        fi

                        # Remove downloaded installation packages.
                        "${RM}" /opt/*mysql*

                fi
        fi
        count="$((count + 1))"
done

if [ ! -x /usr/bin/mysql ] && [ "${count}" = "5" ]
then
        "${send_email_script}" "INSTALLATION ERROR MYSQL" "I believe that mysql server hasn't installed correctly, please investigate" "ERROR"
else
        "${TOUCH}" "${install_my_sql_client_script}"
fi
