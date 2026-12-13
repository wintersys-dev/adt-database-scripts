#!/bin/sh
#: Name:        list_repository.sh
#: Purpose:     Checks a GitLab project state ("full", "empty", or "none") via REST API v4 (public first, authenticated fallback).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       list_repository.sh <repository_name> <repository_ownername>
#:              list_repository.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] The name/slug of the GitLab project to inspect.
#:              $2         [Required] The GitLab username or group path (repository owner).
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - External binaries: cat, curl, cut, echo, grep, jq, mktemp, printf, rm, sed
#:              Exit Codes:
#:              0          Project state ("full", "empty", or "none") printed to stdout
#:              1          Missing arguments, layout faults, connection error, or unexpected HTTP code
#:              401        Unauthorized (invalid or expired APPLICATIONREPOSITORYTOKEN)
#:              403        Forbidden (token lacks permissions to inspect target project)
#:              429        Rate Limit Exceeded
#:              500        GitLab Gateway or Remote Server Exception (5xx)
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

if [ -z "${1}" ] || [ -z "${2}" ]
then
	"${ECHO}" "Error: Repository name and repository ownername arguments are required." >&2
	"${ECHO}" "Usage: $0 <repository_name> <repository_ownername>" >&2
	exit 1
fi

repository_name="${1}"
repository_ownername="${2}"

tmp_response="$(${MKTEMP} /tmp/repo_list.XXXXXX.json)"

cleanup() {
	"${RM}" -f "${tmp_response}"
}
trap cleanup EXIT INT TERM

encoded_project="$(${ECHO} "${repository_ownername}/${repository_name}" | ${SED} 's/\//%2F/g')"
api_base="https://gitlab.com/api/v4"
project_endpoint="${api_base}/projects/${encoded_project}"

# 1. Attempt unauthenticated lookup first (works for public projects without touching credentials)
set +e
PROJECT_HTTP_CODE=$("${CURL}" -s --connect-timeout 15 \
-o "${tmp_response}" \
-w "%{http_code}" \
"${project_endpoint}")
set -e

# 2. If public access fails (e.g., 404/403/401 on a private project), retry with PRIVATE-TOKEN
if [ "${PROJECT_HTTP_CODE}" != "200" ]
then
	set +e
	REPOSITORY_TOKEN="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYTOKEN' 2>/dev/null)"
	set -e

	if [ -n "${REPOSITORY_TOKEN}" ] && [ "${REPOSITORY_TOKEN}" != "none" ]
	then
		: > "${tmp_response}"
		set +e
		PROJECT_HTTP_CODE=$("${PRINTF}" 'PRIVATE-TOKEN: %s\n' "${REPOSITORY_TOKEN}" | \
		"${CURL}" -s --connect-timeout 15 -H @- \
		-o "${tmp_response}" \
		-w "%{http_code}" \
		"${project_endpoint}")
		set -e
	fi

	unset REPOSITORY_TOKEN
fi

case "${PROJECT_HTTP_CODE}" in
	200)
		repo_state="$("${JQ}" -r 'if has("empty_repo") then (if .empty_repo then "empty" else "full" end) else "unknown" end' "${tmp_response}" 2>/dev/null || true)"
		if [ "${repo_state}" = "unknown" ]
		then
			# Unauthenticated public response omits empty_repo; check if any branches exist
			branches_code="$("${CURL}" -s --connect-timeout 15 -o "${tmp_response}" -w "%{http_code}" "${project_endpoint}/repository/branches?per_page=1")"
			if [ "${branches_code}" = "200" ] && [ "$("${JQ}" -r 'length // 0' "${tmp_response}" 2>/dev/null || true)" -gt 0 ] 2>/dev/null
			then
				repo_state="full"
			else
				repo_state="empty"
			fi
		fi
		"${PRINTF}" '%s\n' "${repo_state:-empty}"
		exit 0
		;;
	404)
		"${PRINTF}" '%s\n' "none"
		exit 0
		;;
	*)
		error_reason="$("${JQ}" -r '.message // .error // empty' "${tmp_response}" 2>/dev/null || true)"
		[ -z "${error_reason}" ] && [ -s "${tmp_response}" ] && error_reason="$("${CAT}" "${tmp_response}" 2>/dev/null)"
		"${PRINTF}" '%s\n' "Error ${PROJECT_HTTP_CODE:-UNKNOWN}: ${error_reason:-Failed to inspect GitLab project ${repository_ownername}/${repository_name}}" >&2
		exit 1
		;;
esac


exit 0
