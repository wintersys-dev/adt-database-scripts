#!/bin/sh
#: Name:        InitialiseDatastoreSettings.sh
#: Purpose:     Initialises S3 datastore credentials and provider configuration profiles across all configured endpoints.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InitialiseDatastoreSettings.sh [multi_region_rclone]
#:              InitialiseDatastoreSettings.sh [-h|--help]
#:              Parameters:
#:              $1         [Optional] Multi-region rclone flag passed through to PerformInitialiseDatastoreSettings.sh
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat if unset
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/services/datastore/PerformInitialiseDatastoreSettings.sh
#:              - External binaries: cat, echo, grep, cut, tr, wc
#:              Exit Codes:
#:              0          All datastore credential profiles initialised cleanly
#:              1          Missing /home/homedir.dat, missing S3 credentials, or driver execution failure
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
####################################################################################
set -e

# Resolve the server toolkit root directory from /home/homedir.dat
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

else
	"${ECHO}" "Application framework configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
perform_initialise_datastore_settings_script="${HOME}/services/datastore/PerformInitialiseDatastoreSettings.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

multi_region_rclone="${1}"

if [ ! -x "${extract_config_value_script}" ]
then
	"${ECHO}" "Error: Configuration extraction helper missing or not executable at ${extract_config_value_script}" >&2
	exit 1
fi

set +e
S3_ACCESS_KEY="$("${extract_config_value_script}" 'S3ACCESSKEY')"
S3_SECRET_KEY="$("${extract_config_value_script}" 'S3SECRETKEY')"
S3_LOCATION="$("${extract_config_value_script}" 'S3LOCATION')"
S3_HOST_BASE="$("${extract_config_value_script}" 'S3HOSTBASE')"
set -e

if [ -z "${S3_ACCESS_KEY}" ] || [ -z "${S3_SECRET_KEY}" ] || [ -z "${S3_HOST_BASE}" ]
then
	"${ECHO}" "Error: Required S3 configuration values (S3ACCESSKEY, S3SECRETKEY, S3HOSTBASE) are missing." >&2
	exit 1
fi

if [ ! -x "${perform_initialise_datastore_settings_script}" ]
then
	"${ECHO}" "Error: Datastore initialisation driver missing or not executable at${perform_initialise_datastore_settings_script}" >&2
	exit 1
fi

pipe_count="$(${ECHO} "${S3_ACCESS_KEY}" | ${TR} -cd '|' | "${WC}" -c)"
no_tokens=$((pipe_count + 1))
count=1

while [ "${count}" -le "${no_tokens}" ]
do
	access_key="$(${ECHO} "${S3_ACCESS_KEY}" | ${CUT} -d '|' -f "${count}")"
	secret_key="$(${ECHO} "${S3_SECRET_KEY}" | ${CUT} -d '|' -f "${count}")"
	location="$(${ECHO} "${S3_LOCATION}" | ${CUT} -d '|' -f "${count}")"
	host_base="$(${ECHO} "${S3_HOST_BASE}" | ${CUT} -d '|' -f "${count}")"

	if [ -z "${access_key}" ] || [ -z "${secret_key}" ] || [ -z "${host_base}" ]
	then
		"${ECHO}" "Error: Incomplete S3 credentials or host_base for datastore endpoint ${count}." >&2
		exit 1
	fi

	if ! "${perform_initialise_datastore_settings_script}" "${access_key}" "${secret_key}" "${location}" "${host_base}" "${count}" "${multi_region_rclone}"
	then
		"${ECHO}" "Error: PerformInitialiseDatastoreSettings.sh failed for datastore endpoint ${count}." >&2
		exit 1
	fi

	count=$((count + 1))
done

exit 0
