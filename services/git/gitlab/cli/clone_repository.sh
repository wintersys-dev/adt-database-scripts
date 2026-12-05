#!/bin/sh
#: Name:        clone_repository.sh
#: Purpose:     Performs a branch-specific shallow Git clone from GitLab (public first, authenticated fallback).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       clone_repository.sh <repository_name> <branch> <destination_directory> <repository_ownername>
#:              clone_repository.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] The name/slug of the GitLab project to clone.
#:              $2         [Required] Target branch name.
#:              $3         [Required] Local destination directory path to clone into.
#:              $4         [Required] The GitLab username or group path (repository owner).
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - External binaries: base64, cat, cut, echo, git, grep, printf, rm
#:              Exit Codes:
#:              0          Project branch cloned cleanly into destination directory
#:              1          Missing arguments, layout faults, or missing credentials
#:              *          Bubbled non-zero exit code from git clone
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
branch="${2}"
destination_directory="${3}"
repository_ownername="${4}"

if [ -z "${repository_name}" ] || [ -z "${branch}" ] || [ -z "${destination_directory}" ] || [ -z "${repository_ownername}" ]
then
	"${ECHO}" "Error: Repository name, branch, destination directory, and repository owner are required." >&2
	"${ECHO}" "Usage: $0 <repository_name> <branch> <destination_directory> <repository_ownername>" >&2
	exit 1
fi

git_base="https://gitlab.com"
repo_url="${git_base}/${repository_ownername}/${repository_name}.git"

export GIT_TERMINAL_PROMPT=0

# 1. Attempt unauthenticated shallow clone first (works for public projects without touching credentials)
set +e
"${GIT}" clone \
--depth 1 \
--branch "${branch}" \
-- "${repo_url}" \
"${destination_directory}" >/dev/null 2>&1
git_status="$?"
set -e

# 2. If public clone fails, clean up any partial directory and retry with oauth2 Basic Auth header
if [ "${git_status}" -ne 0 ]
then
	"${RM}" -rf "${destination_directory}"

	set +e
	REPOSITORY_TOKEN="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYTOKEN' 2>/dev/null)"
	set -e

	if [ -z "${REPOSITORY_TOKEN}" ] || [ "${REPOSITORY_TOKEN}" = "none" ]
	then
		unset GIT_TERMINAL_PROMPT REPOSITORY_TOKEN
		"${ECHO}" "Error: Public git clone failed and no APPLICATIONREPOSITORYTOKEN is configured." >&2
		exit "${git_status}"
	fi

	# GitLab HTTPS uses oauth2:<token> for Basic Auth
	encoded_auth="$(${PRINTF} '%s' "oauth2:${REPOSITORY_TOKEN}" | "${BASE64}" -w0)"
	unset REPOSITORY_TOKEN

	if [ -z "${encoded_auth}" ]
	then
		unset GIT_TERMINAL_PROMPT
		"${ECHO}" "Error: Failed to encode GitLab authentication header." >&2
		exit 1
	fi

	export GIT_CONFIG_COUNT=1
	export GIT_CONFIG_KEY_0="http.extraheader"
	export GIT_CONFIG_VALUE_0="Authorization: Basic ${encoded_auth}"

	set +e
	"${GIT}" clone \
	--depth 1 \
	--branch "${branch}" \
	-- "${repo_url}" \
	"${destination_directory}" >&2
	git_status="$?"
	set -e

	unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 encoded_auth
fi

unset GIT_TERMINAL_PROMPT

if [ "${git_status}" -ne 0 ]
then
	"${ECHO}" "Error: git clone exited with error code ${git_status}." >&2
	exit "${git_status}"
fi

"${ECHO}" "${destination_directory}"
exit 0
