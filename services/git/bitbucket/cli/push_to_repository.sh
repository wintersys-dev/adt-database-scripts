#!/bin/sh
#: Name:        push_to_repository.sh
#: Purpose:     Commits and force-pushes a local directory to Bitbucket via Git CLI.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       push_to_repository.sh <source_directory> <branch> <repository_username> <repository_ownername> <repository_name>
#:              Parameters:
#:              $1         [Required] Local source directory containing content to push.
#:              $2         [Required] Target branch name or "--branch <name>" flag.
#:              $3         [Required] The Bitbucket authentication username.
#:              $4         [Required] The Bitbucket workspace or repository owner name.
#:              $5         [Required] The name/slug of the existing target repository.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - External binaries: base64, cat, echo, find, git, printf, sed
#:              Exit Codes:
#:              0          Directory files committed and force-pushed cleanly via Git CLI
#:              1          Missing arguments, invalid or empty directory, layout faults, or missing credentials
#:              *          Bubbled non-zero exit code from git commit or git push
#:              push_to_repository.sh [-h|--help]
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

else
	echo "Application root configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"

if [ -z "${1}" ] || [ -z "${2}" ] || [ -z "${3}" ] || [ -z "${4}" ] || [ -z "${5}" ]
then
	"${ECHO}" "Error: Source directory, branch, username, owner name, and repository name are required." >&2
	"${ECHO}" "Usage: $0 <source_directory> <branch> <repository_username> <repository_ownername> <repository_name>" >&2
	exit 1
fi

source_directory="${1}"
branch="$(${ECHO} "${2}" | ${SED} 's/^--branch[[:space:]]*//')"
repository_username="${3}"
repository_ownername="${4}"
repository_name="${5}"

if [ ! -d "${source_directory}" ]
then
	"${ECHO}" "Error: Source directory does not exist at ${source_directory}." >&2
	exit 1
fi

set +e
REPOSITORY_TOKEN="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYTOKEN')"
set -e

if [ -z "${REPOSITORY_TOKEN}" ]
then
	"${ECHO}" "Error: Failed to fetch required context variables (APPLICATIONREPOSITORYTOKEN)." >&2
	exit 1
fi

cd "${source_directory}"

if [ -z "$(${FIND} . -path './.git' -prune -o -type f -print)" ]
then
	"${ECHO}" "Error: No files found to push in ${source_directory}." >&2
	exit 1
fi

# Encode credentials via pipe without writing any temporary files to disk
encoded_auth="$(${PRINTF} '%s' "x-bitbucket-api-token-auth:${REPOSITORY_TOKEN}" | "${BASE64}" -w0)"
unset REPOSITORY_TOKEN

if [ -z "${encoded_auth}" ]
then
	"${ECHO}" "Error: Failed to encode Bitbucket authentication header." >&2
	exit 1
fi

# Build the full Git remote URL beforehand
git_base="https://bitbucket.org"
remote_url="${git_base}/${repository_ownername}/${repository_name}.git"

export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="http.extraheader"
export GIT_CONFIG_VALUE_0="Authorization: Basic ${encoded_auth}"
export GIT_TERMINAL_PROMPT=0

set +e
if [ ! -d "${source_directory}/.git" ]
then
	"${GIT}" init -b "${branch}" >/dev/null 2>&1
	if [ "$?" -ne 0 ]
	then
		"${GIT}" init >/dev/null 2>&1
		"${GIT}" checkout -b "${branch}" >/dev/null 2>&1
	fi
else
	"${GIT}" checkout -B "${branch}" >/dev/null 2>&1
fi

"${GIT}" config user.name "${repository_username}"
"${GIT}" config user.email "${repository_username}@users.noreply.bitbucket.org"

"${GIT}" add -A

if ! "${GIT}" diff --cached --quiet || ! "${GIT}" rev-parse --verify HEAD >/dev/null 2>&1
then
	"${GIT}" commit -m "Automated deployment push" >/dev/null 2>&1
	commit_status="$?"
	if [ "${commit_status}" -ne 0 ]
	then
		unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_TERMINAL_PROMPT encoded_auth
		"${ECHO}" "Error: Failed to commit changes in ${source_directory} (exit code: ${commit_status})." >&2
		exit "${commit_status}"
	fi
fi

"${GIT}" remote remove origin >/dev/null 2>&1
"${GIT}" remote add origin "${remote_url}"

"${GIT}" push -f -u origin "${branch}" >&2
git_status="$?"
set -e

unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_TERMINAL_PROMPT encoded_auth

if [ "${git_status}" -ne 0 ]
then
	"${ECHO}" "Error: Git push to ${remote_url} on branch ${branch} failed (exit code: ${git_status})." >&2
	exit "${git_status}"
fi

"${ECHO}" "${remote_url}"
exit 0
