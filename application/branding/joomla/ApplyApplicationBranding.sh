#!/bin/sh
#: Name:        ApplyApplicationBranding.sh
#: Purpose:     When you make extract a backup of your database, you extract out generic placeholder values
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ApplyApplicationBranding.sh [options]
#:              ApplyApplicationBranding.sh [-h|--help]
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
IP_MASK="$("${extract_config_value_script}" 'IPMASK')"
FROM_EMAIL="$("${extract_config_value_script}" 'EMAILUSERNAME')"
DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
WEBSITE_DISPLAY_NAME="$("${extract_config_value_script}" 'WEBSITEDISPLAYNAME' | "${SED}" 's/_/ /g')"
WEBSITE_DISPLAY_NAME_UPPER="$(${ECHO} ${WEBSITE_DISPLAY_NAME}  | ${SED} 's/_/ /g' | "${TR}" '[:lower:]' '[:upper:]')"
WEBSITE_DISPLAY_NAME_LOWER="$(${ECHO} ${WEBSITE_DISPLAY_NAME} | ${SED} 's/_/ /g' | "${TR}" '[:upper:]' '[:lower:]')"
WEBSITE_SUBDOMAIN="$(${ECHO} ${WEBSITE_URL} | ${AWK} -F'.' '{print $1}')"
ROOT_DOMAIN="$(${ECHO} ${WEBSITE_URL} | ${CUT} -d'.' -f2-)"

target=""

if [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:Maria)" = "1" ] || [ "$("${check_config_value_script}" DATABASEINSTALLATIONTYPE:MySQL)" = "1" ] || [ "$("${check_config_value_script}" DATABASEDBaaSINSTALLATIONTYPE:MySQL)" = "1" ]
then
	target="${HOME}/backups/installDB/${WEBSITE_NAME}DB.sql"
else
	target="${HOME}/backups/installDB/${WEBSITE_NAME}DB.psql"
fi

if [ -f ${target} ]
then
	domainspecifier="$(${ECHO} ${WEBSITE_URL} | ${AWK} -F'.' '{ for(i = 1; i <= NF; i++) { print $i; } }' | "${CUT}" -c1-3 | "${TR}" '\n' '-' | "${SED}" 's/-//g')"

	"${SED}" -i "s/ApplicationDomainSpec/${domainspecifier}/g" ${target}
	"${SED}" -i "s/https:\/\/@/https:\/\//g" ${target}
	"${SED}" -i "s/www.applicationdomain.tld/${WEBSITE_URL}/g" ${target}
	"${SED}" -i "s/@applicationdomain.tld/@${ROOT_DOMAIN}/g" ${target}
	"${SED}" -i "s/applicationdomain.tld/${ROOT_DOMAIN}/g" ${target}
	"${SED}" -i "s/http:\/\/mail.applicationdomain.tld/http:\/\/mail.${ROOT_DOMAIN}/g" ${target}
	"${SED}" -i "s/https:\/\/@/https:\/\//g" ${target}

	"${SED}" -i "s/The GreatApplication/${WEBSITE_DISPLAY_NAME}/g" ${target}
	"${SED}" -i "s/GreatApplication/${WEBSITE_DISPLAY_NAME}/g" ${target}
	"${SED}" -i "s/GREATAPPLICATION/${WEBSITE_DISPLAY_NAME_UPPER}/g" ${target}
	"${SED}" -i "s/THE GREATAPPLICATION/${WEBSITE_DISPLAY_NAME_UPPER}/g" ${target}
	FROM_EMAIL="$("${extract_config_value_script}" 'EMAILUSERNAME')"
	"${SED}" -i "s/XXX@YYY/${FROM_EMAIL}/g" ${target}
	"${SED}" -i "s/XXXXXXXXXX/${DB_U}/g" ${target}
	IP_MASK="$("${extract_config_value_script}" 'IPMASK')"
	"${SED}" -i "s/YYYYYYYYYY/${IP_MASK}/g" ${target}
	"${SED}" -i "s/THE THE/THE/g" ${target}
	"${SED}" -i "s/The The/The/g" ${target}

fi
