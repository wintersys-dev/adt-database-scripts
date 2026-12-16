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
        manager="${nala_wrapper_script} --machine-type database "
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
                        # --------------------------------------------------
                        # MySQL configuration
                        # --------------------------------------------------

                        MYSQL_SERIES="mysql-8.4-lts"
                        MYSQL_APT_CONFIG="mysql-apt-config_0.8.40-1_all.deb"

                        # --------------------------------------------------
                        # Install prerequisites
                        # --------------------------------------------------

                        ${update_command}

                        ${install_command} ca-certificates gnupg debconf-utils ${tail_options}

                        # --------------------------------------------------
                        # Download MySQL APT configuration
                        # --------------------------------------------------
        
                        ${WGET} -O "/tmp/${MYSQL_APT_CONFIG}" "https://dev.mysql.com/get/${MYSQL_APT_CONFIG}"

                        # --------------------------------------------------
                        # Preconfigure MySQL APT repository
                        # --------------------------------------------------

                        ${DPKG_SET_SELECTIONS} <<EOF
mysql-apt-config mysql-apt-config/select-server select ${MYSQL_SERIES}
mysql-apt-config mysql-apt-config/select-product select Ok
EOF

                        # --------------------------------------------------
                        # Install repository configuration non-interactively
                        # --------------------------------------------------

                        DEBIAN_FRONTEND=noninteractive ${DPKG} -i "/tmp/${MYSQL_APT_CONFIG}"

                        ${RM} -f "/tmp/${MYSQL_APT_CONFIG}"

                        # --------------------------------------------------
                        # Update package information
                        # --------------------------------------------------

                        ${update_command}

                        # --------------------------------------------------
                        # Install Oracle MySQL Server
                        # --------------------------------------------------

                        ${install_command} mysql-server ${tail_options}

                        # --------------------------------------------------
                        # Verify installation
                        # --------------------------------------------------

                        ${MYSQL} --version

                fi

                if [ "${BUILDOS}" = "debian" ]
                then

                        # --------------------------------------------------
                        # MySQL configuration
                        # --------------------------------------------------

                        MYSQL_SERIES="mysql-8.4-lts"
                        MYSQL_APT_CONFIG="mysql-apt-config_0.8.40-1_all.deb"

                        # --------------------------------------------------
                        # Install prerequisites
                        # --------------------------------------------------

                        ${update_command}

                        ${install_command} ca-certificates gnupg debconf-utils ${tail_options}

                        # --------------------------------------------------
                        # Download MySQL APT configuration
                        # --------------------------------------------------
        
                        ${WGET} -O "/tmp/${MYSQL_APT_CONFIG}" "https://dev.mysql.com/get/${MYSQL_APT_CONFIG}"

                        # --------------------------------------------------
                        # Preconfigure MySQL APT repository
                        # --------------------------------------------------

                        ${DPKG_SET_SELECTIONS} <<EOF
mysql-apt-config mysql-apt-config/select-server select ${MYSQL_SERIES}
mysql-apt-config mysql-apt-config/select-product select Ok
EOF

                        # --------------------------------------------------
                        # Install repository configuration non-interactively
                        # --------------------------------------------------

                        DEBIAN_FRONTEND=noninteractive ${DPKG} -i "/tmp/${MYSQL_APT_CONFIG}"

                        ${RM} -f "/tmp/${MYSQL_APT_CONFIG}"

                        # --------------------------------------------------
                        # Update package information
                        # --------------------------------------------------

                        ${update_command}

                        # --------------------------------------------------
                        # Install Oracle MySQL Server
                        # --------------------------------------------------

                        ${install_command} mysql-server ${tail_options}

                        # --------------------------------------------------
                        # Verify installation
                        # --------------------------------------------------

                        ${MYSQL} --version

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


