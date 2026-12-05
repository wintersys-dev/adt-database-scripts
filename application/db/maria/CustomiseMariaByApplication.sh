#!/bin/sh
#: Name:        CustomiseMariaByApplication.sh
#: Purpose:     If the Maria Database needs any settings set specifically for an application,
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       CustomiseMariaByApplication.sh [options]
#:              CustomiseMariaByApplication.sh [-h|--help]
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
check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
install_ser_fix_script="${HOME}/installation/InstallSerFix.sh"

HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
WEBSITE_NAME="$(${ECHO} ${WEBSITE_URL} | ${AWK} -F'.' '{print $2}')"
BUILDOS="$("${extract_config_value_script}" 'BUILDOS')"

HOST=""

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:DBaaS)" = "1" ]
then
	HOST="$("${extract_config_value_script}" 'DBIDENTIFIER')"
else
	HOST="$("${extract_config_value_script}" 'MYPUBLICIP')"
fi

if [ "$("${check_config_value_script}" APPLICATION:moodle)" = "1" ]
then
	"${SED}" -i '/^\[mysqld\]/a binlog_format=mixed' /etc/mysql/my.cnf
	"${SED}" -i '/^\[mysqld\]/a innodb_large_prefix=1' /etc/mysql/my.cnf
	"${SED}" -i '/^\[mysqld\]/a innodb_file_per_table=ON' /etc/mysql/my.cnf
	"${SED}" -i '/^\[mysqld\]/a innodb_default_row_format=dynamic' /etc/mysql/my.cnf
	"${SED}" -i '/^\[mysqld\]/a innodb_file_format=Barracuda' /etc/mysql/my.cnf
fi

if [ "$("${check_config_value_script}" APPLICATION:wordpress)" = "1" ]
then
	"${install_ser_fix_script}" ${BUILDOS}

	if [ -f ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql ]
	then
		"${CAT}" ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql | /usr/local/bin/serfix > ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql.fixed
		"${MV}" ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql.fixed ${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql
	fi
fi
