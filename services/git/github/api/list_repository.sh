#!/bin/sh
#: Name:        list_repository.sh
#: Purpose:     Checks a GitHub repository state ("full", "empty", or "none") via REST API (public first, authenticated fallback).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       list_repository.sh <repository_name> <repository_ownername>
#:              list_repository.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] The name/slug of the repository to inspect.
#:              $2         [Required] The GitHub organisation or account owner name.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - External binaries: cat, curl, cut, echo, grep, jq, mktemp, printf, rm
#:              Exit Codes:
#:              0          Repository state ("full", "empty", or "none") printed to stdout
#:              1          Missing arguments, layout faults, connection error, or unexpected HTTP code
#:              401        Unauthorized (invalid or expired APPLICATIONREPOSITORYTOKEN)
#:              403        Forbidden (token lacks permissions to inspect target repository)
#:              429        Rate Limit Exceeded
#:              500        GitHub Gateway or Remote Server Exception (5xx)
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

repository_name="${1}"
repository_ownername="${2}"

if [ -z "${repository_name}" ] || [ -z "${repository_ownername}" ]
then
	"${ECHO}" "Error: Repository name and repository ownername arguments are required." >&2
	"${ECHO}" "Usage: $0 <repository_name> <repository_ownername>" >&2
	exit 1
fi

tmp_response="$(${MKTEMP} /tmp/gh_repo_list.XXXXXX.json)"

cleanup() {
	"${RM}" -f "${tmp_response}"
}
trap cleanup EXIT INT TERM

api_base="https://api.github.com"
repo_endpoint="${api_base}/repos/${repository_ownername}/${repository_name}"
commits_endpoint="${repo_endpoint}/commits?per_page=1"

# 1. Attempt unauthenticated repository lookup first (works for public repos without touching credentials)
set +e
REPO_HTTP_CODE=$("${CURL}" -s --connect-timeout 15 \
-H "Accept: application/vnd.github+json" \
-o "${tmp_response}" \
-w "%{http_code}" \
"${repo_endpoint}")
set -e

USE_AUTH=0

# 2. If public access fails (e.g., 404 on a private repo, or 403/429 unauthenticated rate limit), retry with Bearer token
if [ "${REPO_HTTP_CODE}" != "200" ]
then
	set +e
	REPOSITORY_TOKEN="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYTOKEN' 2>/dev/null)"
	set -e

	if [ -n "${REPOSITORY_TOKEN}" ] && [ "${REPOSITORY_TOKEN}" != "none" ]
	then
		USE_AUTH=1
		: > "${tmp_response}"
		set +e
		REPO_HTTP_CODE=$("${PRINTF}" 'Authorization: Bearer %s\n' "${REPOSITORY_TOKEN}" | \
		"${CURL}" -s --connect-timeout 15 -H @- \
		-H "Accept: application/vnd.github+json" \
		-o "${tmp_response}" \
		-w "%{http_code}" \
		"${repo_endpoint}")
		set -e
	fi
fi

case "${REPO_HTTP_CODE}" in
	000)
		unset REPOSITORY_TOKEN
		"${ECHO}" "Error 000: Connection failed or timed out while reaching ://github.com." >&2
		exit 1
		;;
	200)
		;;
	404)
		unset REPOSITORY_TOKEN
		"${ECHO}" "none"
		exit 0
		;;
	401)
		unset REPOSITORY_TOKEN
		"${ECHO}" "Error 401: Unauthorized. Your APPLICATIONREPOSITORYTOKEN is invalid or has expired." >&2
		exit 1
		;;
	403)
		unset REPOSITORY_TOKEN
		"${ECHO}" "Error 403: Forbidden. Token lacks permissions or rate limit exceeded for ${repository_ownername}/${repository_name}." >&2
		exit 1
		;;
	429)
		unset REPOSITORY_TOKEN
		"${ECHO}" "Error 429: Rate Limit Exceeded. Back off request frequency." >&2
		exit 1
		;;
	5*)
		unset REPOSITORY_TOKEN
		"${ECHO}" "Error ${REPO_HTTP_CODE}: GitHub Gateway or Remote Server Exception." >&2
		exit 1
		;;
	*)
		REPO_BODY="$(${CAT} "${tmp_response}" 2>/dev/null)"
		unset REPOSITORY_TOKEN
		"${ECHO}" "Error ${REPO_HTTP_CODE}: Remote endpoint refused connection or threw an unexpected code." >&2
		"${ECHO}" "API Detail: ${REPO_BODY}" >&2
		exit 1
		;;
esac

# 3. Query /commits using the same auth mode that succeeded for the repository metadata
: > "${tmp_response}"
if [ "${USE_AUTH}" -eq 1 ]
then
	set +e
	COMMITS_HTTP_CODE=$("${PRINTF}" 'Authorization: Bearer %s\n' "${REPOSITORY_TOKEN}" | \
	"${CURL}" -s --connect-timeout 15 -H @- \
	-H "Accept: application/vnd.github+json" \
	-o "${tmp_response}" \
	-w "%{http_code}" \
	"${commits_endpoint}")
	set -e
else
	set +e
	COMMITS_HTTP_CODE=$("${CURL}" -s --connect-timeout 15 \
	-H "Accept: application/vnd.github+json" \
	-o "${tmp_response}" \
	-w "%{http_code}" \
	"${commits_endpoint}")
	set -e
fi

unset REPOSITORY_TOKEN

case "${COMMITS_HTTP_CODE}" in
	200)
		commit_count="$("${JQ}" -r 'length // 0' "${tmp_response}" 2>/dev/null || true)"
		if [ "${commit_count:-0}" -gt 0 ] 2>/dev/null
		then
			"${PRINTF}" '%s\n' "full"
		else
			"${PRINTF}" '%s\n' "empty"
		fi
		exit 0
		;;
	409)
		# GitHub returns HTTP 409 ("Git Repository is empty") when querying /commits on a repo with 0 commits
		"${PRINTF}" '%s\n' "empty"
		exit 0
		;;
	*)
		error_reason="$("${JQ}" -r '.message // empty' "${tmp_response}" 2>/dev/null || true)"
		[ -z "${error_reason}" ] && [ -s "${tmp_response}" ] && error_reason="$("${CAT}" "${tmp_response}" 2>/dev/null)"
		"${PRINTF}" '%s\n' "Error ${COMMITS_HTTP_CODE:-UNKNOWN}: ${error_reason:-Failed to query repository commits}" >&2
		exit 1
		;;
esac


exit 0
