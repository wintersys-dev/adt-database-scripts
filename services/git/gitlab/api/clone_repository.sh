#!/bin/sh
#: Name:        clone_repository.sh
#: Purpose:     Downloads and extracts a GitLab project branch archive via REST API v4 (public first, authenticated fallback).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       clone_repository.sh <repository_name> <branch> <destination_directory> <repository_ownername>
#:              clone_repository.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] The name/slug of the GitLab project to download.
#:              $2         [Required] Target branch name.
#:              $3         [Required] Local destination directory for the extracted files.
#:              $4         [Required] The GitLab username or group path (repository owner).
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - External binaries: cat, curl, cut, echo, grep, mkdir, mktemp, printf, rm, sed, tar
#:              Exit Codes:
#:              0          Project archive downloaded and extracted cleanly
#:              1          Missing arguments, layout faults, extraction error, or unexpected HTTP code
#:              401        Unauthorized (invalid or expired APPLICATIONREPOSITORYTOKEN)
#:              403        Forbidden (token lacks read permissions for target project)
#:              404        Not Found (project or branch does not exist)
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

tmp_archive="$(${MKTEMP} /tmp/repo_archive.XXXXXX.tar.gz)"

cleanup() {
	"${RM}" -f "${tmp_archive}"
}
trap cleanup EXIT INT TERM

# URL-encode slashes in owner/project path for GitLab v4 API
#encoded_project="$(/bin/echo "${repository_ownername}/${repository_name}" | /usr/bin/sed 's/\//%2F/g')"
#api_base="https://gitlab.com/api/v4"
#endpoint_url="${api_base}/projects/${encoded_project}/repository/archive.tar.gz?sha=${branch}"

# URL-encode slashes in owner/project path and branch name for GitLab v4 API
encoded_project="$(${ECHO} "${repository_ownername}/${repository_name}" | ${SED} 's|/|%2F|g')"
encoded_branch="$(${ECHO} "${branch}" | ${SED} 's|/|%2F|g')"
api_base="https://gitlab.com/api/v4"
endpoint_url="${api_base}/projects/${encoded_project}/repository/archive.tar.gz?sha=${encoded_branch}"

# 1. Attempt unauthenticated download first (works for public projects without touching credentials)
set +e
HTTP_CODE=$("${CURL}" -s -L --connect-timeout 15 \
-o "${tmp_archive}" \
-w "%{http_code}" \
"${endpoint_url}")
set -e

# 2. If public access fails (e.g., 404/403/401 on a private project), retry with PRIVATE-TOKEN
if [ "${HTTP_CODE}" != "200" ]
then
	set +e
	REPOSITORY_TOKEN="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYTOKEN' 2>/dev/null)"
	set -e

	if [ -n "${REPOSITORY_TOKEN}" ] && [ "${REPOSITORY_TOKEN}" != "none" ]
	then
		"${RM}" -f "${tmp_archive}"
		set +e
		HTTP_CODE=$("${PRINTF}" 'PRIVATE-TOKEN: %s\n' "${REPOSITORY_TOKEN}" | \
		"${CURL}" -s -L --connect-timeout 15 -H @- \
		-o "${tmp_archive}" \
		-w "%{http_code}" \
		"${endpoint_url}")
		set -e
	fi

	unset REPOSITORY_TOKEN
fi

case "${HTTP_CODE}" in
	000)
		"${ECHO}" "Error 000: Connection failed or timed out while reaching gitlab.com." >&2
		exit 1
		;;
	200)
		"${MKDIR}" -p "${destination_directory}"
		set +e
		"${TAR}" -xzf "${tmp_archive}" -C "${destination_directory}" --strip-components=1 >&2
		tar_status="$?"
		set -e

		if [ "${tar_status}" -ne 0 ]
		then
			"${ECHO}" "Error: Failed to extract project archive into ${destination_directory}." >&2
			exit 1
		fi

		"${ECHO}" "${destination_directory}"
		exit 0
		;;
	401)
		"${ECHO}" "Error 401: Unauthorized. Your APPLICATIONREPOSITORYTOKEN is invalid or has expired." >&2
		exit 1
		;;
	403)
		"${ECHO}" "Error 403: Forbidden. Token lacks read permissions for ${repository_ownername}/${repository_name}." >&2
		exit 1
		;;
	404)
		"${ECHO}" "Error 404: Not Found. Project ${repository_ownername}/${repository_name} or branch '${branch}' does not exist." >&2
		exit 1
		;;
	429)
		"${ECHO}" "Error 429: Rate Limit Exceeded. Back off request frequency." >&2
		exit 1
		;;
	5*)
		"${ECHO}" "Error ${HTTP_CODE}: GitLab Gateway or Remote Server Exception." >&2
		exit 1
		;;
	*)
		"${ECHO}" "Error ${HTTP_CODE}: Remote endpoint refused connection or threw an unexpected code." >&2
		exit 1
		;;
esac

exit 0
