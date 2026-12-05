#!/bin/sh
#: Name:        RemoveApplicationBranding.sh
#: Purpose:     When you make a backup of your database, you extract out deployment specific values
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       RemoveApplicationBranding.sh [options]
#:              RemoveApplicationBranding.sh [-h|--help]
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

HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
WEBSITE_NAME="$(${ECHO} ${WEBSITE_URL} | ${AWK} -F'.' '{print $2}')"
ROOT_DOMAIN="$(${ECHO} ${WEBSITE_URL} | ${CUT} -d'.' -f2-)"
DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
WEBSITE_DISPLAY_NAME="$("${extract_config_value_script}" 'WEBSITEDISPLAYNAME' | "${SED}" 's/_/ /g')"
WEBSITE_DISPLAY_NAME_UPPER="$(${ECHO} ${WEBSITE_DISPLAY_NAME}  | ${SED} 's/_/ /g' | "${TR}" '[:lower:]' '[:upper:]')"
WEBSITE_DISPLAY_NAME_LOWER="$(${ECHO} ${WEBSITE_DISPLAY_NAME} | ${SED} 's/_/ /g' | "${TR}" '[:upper:]' '[:lower:]')"
IP_MASK="$("${extract_config_value_script}" 'IPMASK')"

target=""

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria)" = "1" ] || [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
then
	target="applicationDB.sql"
else
	target="applicationDB.psql"
fi

domainspecifier="$(${ECHO} ${WEBSITE_URL} | ${AWK} -F'.' '{ for(i = 1; i <= NF; i++) { print $i; } }' | "${CUT}" -c1-3 | "${TR}" '\n' '-' | "${SED}" 's/-//g')"

if [ -f ${target} ]
then
	"${SED}" -i "s/${domainspecifier}/ApplicationDomainSpec/g" ${target}
	"${SED}" -i "s/${WEBSITE_URL}/www.applicationdomain.tld/g" ${target}
	"${SED}" -i "s/@${ROOT_DOMAIN}/@applicationdomain.tld/g" ${target}
	"${SED}" -i "s/${ROOT_DOMAIN}/applicationdomain.tld/g" ${target}
	"${SED}" -i "s/${WEBSITE_DISPLAY_NAME}/GreatApplication/g" ${target}
	"${SED}" -i "s/${WEBSITE_DISPLAY_NAME_UPPER}/GREATAPPLICATION/g" ${target}
	"${SED}" -i "s/${WEBSITE_DISPLAY_NAME_LOWER}-online/application-online/g" ${target}
	"${SED}" -i "s/${DB_U}/XXXXXXXXXX/g" ${target}
	"${SED}" -i "s/@@mail/@mail/g" ${target}
	"${SED}" -i "s/${IP_MASK}/YYYYYYYYYY/g" ${target}
fi
