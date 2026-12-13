#!/bin/sh
#: Name:        list_repository.sh
#: Purpose:     Checks a Bitbucket repository state ("full", "empty", or "none") via REST API (public first, authenticated fallback).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       list_repository.sh <repository_name> <repository_ownername>
#:              list_repository.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] The name/slug of the repository to inspect.
#:              $2         [Required] The Bitbucket workspace or repository owner name.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - External binaries: base64, cat, chmod, curl, cut, echo, grep, jq, mktemp, printf, rm, tr
#:              Exit Codes:
#:              0          Repository state ("full", "empty", or "none") printed to stdout
#:              1          Missing arguments, layout faults, connection error, or unexpected HTTP code
#:              401        Unauthorized (invalid or expired APPLICATIONREPOSITORYTOKEN or email)
#:              403        Forbidden (token lacks permissions to inspect target repository)
#:              429        Rate Limit Exceeded
#:              500        Bitbucket Gateway or Remote Server Exception (5xx)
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

tmp_response="$(${MKTEMP} /tmp/bb_repo_list.XXXXXX.json)"
tmp_curl_cfg="$(${MKTEMP} /tmp/bb_curl_cfg.XXXXXX)"
"${CHMOD}" 600 "${tmp_response}" "${tmp_curl_cfg}"

cleanup() {
	"${RM}" -f "${tmp_response}" "${tmp_curl_cfg}"
}
trap cleanup EXIT INT TERM

api_base="https://api.bitbucket.org/2.0"
repo_endpoint="${api_base}/repositories/${repository_ownername}/${repository_name}"
commits_endpoint="${repo_endpoint}/commits?pagelen=1"

use_auth=0

# 1. Attempt unauthenticated lookup first (works for public repositories)
set +e
REPO_HTTP_CODE=$("${CURL}" -s --connect-timeout 15 \
-o "${tmp_response}" \
-w "%{http_code}" \
"${repo_endpoint}")
set -e

# 2. If public access fails, load credentials and build a secure 0600 curl config file
if [ "${REPO_HTTP_CODE}" != "200" ]
then
	set +e
	REPOSITORY_TOKEN="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYTOKEN' 2>/dev/null)"
	ATLASSIAN_EMAIL="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYEMAIL' 2>/dev/null)"
	set -e

	if [ -n "${REPOSITORY_TOKEN}" ] && [ "${REPOSITORY_TOKEN}" != "none" ]
	then
		if [ -n "${ATLASSIAN_EMAIL}" ] && [ "${ATLASSIAN_EMAIL}" != "none" ]
		then
			encoded_auth="$(${PRINTF} '%s' "${ATLASSIAN_EMAIL}:${REPOSITORY_TOKEN}" | "${BASE64}" -w0 2>/dev/null || "${PRINTF}" '%s' "${ATLASSIAN_EMAIL}:${REPOSITORY_TOKEN}" | "${BASE64}" | "${TR}" -d '\r\n')"
			"${PRINTF}" 'header = "Authorization: Basic %s"\n' "${encoded_auth}" > "${tmp_curl_cfg}"
			unset encoded_auth
		else
			"${PRINTF}" 'header = "Authorization: Bearer %s"\n' "${REPOSITORY_TOKEN}" > "${tmp_curl_cfg}"
		fi

		use_auth=1
		: > "${tmp_response}"
		set +e
		REPO_HTTP_CODE=$("${CURL}" -s --connect-timeout 15 \
		--config "${tmp_curl_cfg}" \
		-o "${tmp_response}" \
		-w "%{http_code}" \
		"${repo_endpoint}")
		set -e
	fi

	unset REPOSITORY_TOKEN ATLASSIAN_EMAIL
fi

case "${REPO_HTTP_CODE}" in
	000)
		"${ECHO}" "Error 000: Connection failed or timed out while reaching api.bitbucket.org." >&2
		exit 1
		;;
	200)
		;;
	404)
		"${ECHO}" "none"
		exit 0
		;;
	401)
		"${ECHO}" "Error 401: Unauthorized. Your APPLICATIONREPOSITORYTOKEN or APPLICATIONREPOSITORYEMAIL is invalid or has expired." >&2
		exit 1
		;;
	403)
		"${ECHO}" "Error 403: Forbidden. Token lacks permissions to inspect ${repository_ownername}/${repository_name}." >&2
		exit 1
		;;
	429)
		"${ECHO}" "Error 429: Rate Limit Exceeded. Back off request frequency." >&2
		exit 1
		;;
	5*)
		"${ECHO}" "Error ${REPO_HTTP_CODE}: Bitbucket Gateway or Remote Server Exception." >&2
		exit 1
		;;
	*)
		REPO_BODY="$(${CAT} "${tmp_response}" 2>/dev/null)"
		"${ECHO}" "Error ${REPO_HTTP_CODE}: Remote endpoint refused connection or threw an unexpected code." >&2
		"${ECHO}" "API Detail: ${REPO_BODY}" >&2
		exit 1
		;;
esac

# 3. Check whether the repository has any commits ("full" vs "empty")
: > "${tmp_response}"
set +e
if [ "${use_auth}" -eq 1 ]
then
	COMMITS_HTTP_CODE=$("${CURL}" -s --connect-timeout 15 \
	--config "${tmp_curl_cfg}" \
	-o "${tmp_response}" \
	-w "%{http_code}" \
	"${commits_endpoint}")
else
	COMMITS_HTTP_CODE=$("${CURL}" -s --connect-timeout 15 \
	-o "${tmp_response}" \
	-w "%{http_code}" \
	"${commits_endpoint}")
fi
set -e

case "${COMMITS_HTTP_CODE}" in
	200)
		commit_count="$("${JQ}" -r '.values | length // 0' "${tmp_response}" 2>/dev/null || true)"
		if [ "${commit_count:-0}" -gt 0 ] 2>/dev/null
		then
			"${PRINTF}" '%s\n' "full"
		else
			"${PRINTF}" '%s\n' "empty"
		fi
		exit 0
		;;
	404|409)
		"${PRINTF}" '%s\n' "empty"
		exit 0
		;;
	*)
		error_reason="$("${JQ}" -r '.error.message // .message // empty' "${tmp_response}" 2>/dev/null || true)"
		[ -z "${error_reason}" ] && [ -s "${tmp_response}" ] && error_reason="$("${CAT}" "${tmp_response}" 2>/dev/null)"
		"${PRINTF}" '%s\n' "Error ${COMMITS_HTTP_CODE:-UNKNOWN}: ${error_reason:-Failed to query repository commits}" >&2
		exit 1
		;;
esac

