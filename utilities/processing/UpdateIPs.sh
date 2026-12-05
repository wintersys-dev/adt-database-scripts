#!/bin/sh
#: Name:        UpdateIPs.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (UpdateIPs.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       UpdateIPs.sh [options]
#:              UpdateIPs.sh [-h|--help]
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
get_ip_script="${HOME}/utilities/processing/GetIP.sh"
get_public_ip_script="${HOME}/utilities/processing/GetPublicIP.sh"
put_to_datastore_script="${HOME}/services/datastore/config/wrapper/PutToDatastore.sh"
put_to_datastore_script_2="${HOME}/services/datastore/operations/PutToDatastore.sh"

WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
MULTI_REGION="$("${extract_config_value_script}" 'MULTIREGION')"

ip="$("${get_ip_script}")"
public_ip="$("${get_public_ip_script}")"

#Sometimes (very rarely) the ip is not set for some reason so have to hope we are alright next time instead
if [ "${ip}" = "" ] || [ "${public_ip}" = "" ]
then
	exit
fi

"${put_to_datastore_script}" "config" "${ip}" "databaseip/" "local" "no"
"${put_to_datastore_script}" "config" "${public_ip}" "databasepublicip/" "local" "no"

if [ "${MULTI_REGION}" = "1" ]
then
	multi_region_bucket="$(${ECHO} ${WEBSITE_URL} | ${SED} 's/\./-/g')-multi-region"
	"${put_to_datastore_script_2}" "multi-region" "${public_ip}" "dbaas_ips" "distributed" "no"
fi
