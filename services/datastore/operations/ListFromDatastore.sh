#!/bin/sh
#: Name:        ListFromDatastore.sh
#: Purpose:     Context-aware S3 datastore object and sub-path metadata listing utility.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ListFromDatastore.sh <bucket_type> <file_to_list> [additional_specifier]
#:              ListFromDatastore.sh [-h|--help]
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

if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi
else
	"${ECHO}" "Error: Application root configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
DATASTORE_TOOL="$("${extract_build_style_values_script}" "DATASTORETOOL" | ${AWK} -F':' '{print $2}')"
datastore_cache_script="${HOME}/services/datastore/operations/DatastoreCache.sh"
resolve_bucket_name_script="${HOME}/services/datastore/operations/ResolveBucketName.sh"
perform_list_from_datastore_script="${HOME}/services/datastore/operations/${DATASTORE_TOOL}/PerformListFromDatastore.sh"

if [ ! -d "${HOME}/runtime/logs/datastore" ]
then
	"${MKDIR}" -p "${HOME}/runtime/logs/datastore"
fi

LOG_FILE="${HOME}/runtime/logs/datastore/ListFromDatastore.log"

log_error()
{
	error_msg="[$(${DATE} '+%Y-%m-%d %H:%M:%S')] ERROR: ${1}"
	"${ECHO}" "${error_msg}" >&2

	if [ -w "${LOG_FILE}" ] || [ -w "$(${DIRNAME} "${LOG_FILE}")" ]
	then
		"${ECHO}" "${error_msg}" >> "${LOG_FILE}"
	fi
}

if [ -z "${1:-}" ] || [ -z "${2:-}" ]
then
	log_error "2 arguments are required and 1 optional argument"
	"${ECHO}" "Usage: $0 <bucket_type> <file_to_list> [additional_specifier]" >&2
	exit 1
fi

bucket_type="${1}"
file_to_list="${2}"
additional_specifier="${3:-}"

if [ "${file_to_list}" = "root" ]
then
	file_to_list=""
fi

cache_script="${datastore_cache_script}"
cache_key="${file_to_list:-root}"

# Serve fresh cached listing immediately if available
if [ -x "${cache_script}" ]
then
	if "${cache_script}" list "${bucket_type}" "${cache_key}" "${additional_specifier}"
	then
		exit 0
	fi
fi

resolver_script="${resolve_bucket_name_script}"
if [ ! -f "${resolver_script}" ] || [ ! -x "${resolver_script}" ]
then
	"${ECHO}" "Error: Bucket resolver script missing or not executable at ${resolver_script}" >&2
	exit 1
fi

active_bucket="$("${resolver_script}" "${bucket_type}" "${additional_specifier}")"
execution_driver="${perform_list_from_datastore_script}"

tmp_list="${HOME}/runtime/logs/datastore/.list_tmp.$$"
trap '/bin/rm -f "${tmp_list}"' EXIT INT TERM

if ! "${execution_driver}" "${active_bucket}/${file_to_list}" > "${tmp_list}"
then
	# Stale-if-error fallback: serve expired cached listing if S3 is temporarily unreachable
	if [ -x "${cache_script}" ]
	then
		if "${cache_script}" stale-list "${bucket_type}" "${cache_key}" "${additional_specifier}"
		then
			exit 0
		fi
	fi
	log_error "PerformListFromDatastore.sh driver execution failed returned an error code"
	exit 1
fi

"${CAT}" "${tmp_list}"

# Cache non-empty listings; invalidate stale cache if S3 returned an empty listing
if [ -x "${cache_script}" ]
then
	if [ -s "${tmp_list}" ]
	then
		"${cache_script}" set-list "${bucket_type}" "${cache_key}" "${tmp_list}" "${additional_specifier}" || true
	else
		"${cache_script}" invalidate "${bucket_type}" "${cache_key}" "${additional_specifier}" || true
	fi
fi

exit 0

