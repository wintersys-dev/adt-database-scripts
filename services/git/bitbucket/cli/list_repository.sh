#!/bin/sh
#: Name:        list_repository.sh
#: Purpose:     Checks a Bitbucket Git repository state ("full", "empty", or "none") via Git CLI (public first, authenticated fallback).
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
#:              - External binaries: base64, cat, cut, echo, git, grep, printf, tr
#:              Exit Codes:
#:              0          Repository state ("full", "empty", or "none") printed to stdout
#:              1          Missing arguments, layout faults, authentication error, or network failure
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

repo_url="https://bitbucket.org/${repository_ownername}/${repository_name}.git"

export GIT_TERMINAL_PROMPT=0

# 1. Attempt unauthenticated ls-remote first
set +e
ls_output="$(${GIT} ls-remote "${repo_url}" 2>&1)"
git_status="$?"
set -e

# 2. If unauthenticated ls-remote fails, retry with Bitbucket Basic Auth header
if [ "${git_status}" -ne 0 ]
then
	set +e
	REPOSITORY_TOKEN="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYTOKEN' 2>/dev/null)"
	set -e

	if [ -n "${REPOSITORY_TOKEN}" ] && [ "${REPOSITORY_TOKEN}" != "none" ]
	then
		encoded_auth="$(${PRINTF} '%s' "x-bitbucket-api-token-auth:${REPOSITORY_TOKEN}" | "${BASE64}" | "${TR}" -d '\n')"
		unset REPOSITORY_TOKEN

		if [ -z "${encoded_auth}" ]
		then
			unset GIT_TERMINAL_PROMPT
			"${ECHO}" "Error: Failed to encode Bitbucket authentication header." >&2
			exit 1
		fi

		export GIT_CONFIG_COUNT=1
		export GIT_CONFIG_KEY_0="http.extraheader"
		export GIT_CONFIG_VALUE_0="Authorization: Basic ${encoded_auth}"

		set +e
		ls_output="$(${GIT} ls-remote "${repo_url}" 2>&1)"
		git_status="$?"
		set -e

		unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 encoded_auth
	else
		unset REPOSITORY_TOKEN
	fi
fi

unset GIT_TERMINAL_PROMPT

if [ "${git_status}" -ne 0 ]
then
	if "${ECHO}" "${ls_output}" | "${GREP}" -qiE 'not found|does not exist'
	then
		"${ECHO}" "none"
		exit 0
	else
		"${ECHO}" "Error: git ls-remote failed for ${repository_ownername}/${repository_name}: ${ls_output}" >&2
		exit 1
	fi
fi

if "${ECHO}" "${ls_output}" | "${GREP}" -q 'HEAD'
then
	"${ECHO}" "full"
else
	"${ECHO}" "empty"
fi

exit 0
