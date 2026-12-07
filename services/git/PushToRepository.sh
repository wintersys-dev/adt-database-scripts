#!/bin/sh
#: Name:        PushToRepository.sh
#: Purpose:     Orchestrates repository push operations across configured Git providers.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       PushToRepository.sh <source_directory> <repository_name> [repository_branch] [repository_provider] [repository_owner] [repository_username]
#:              PushToRepository.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] Local source directory containing content to push.
#:              $2         [Required] The name/slug of the target repository.
#:              $3         [Optional] Target branch name (defaults to "main").
#:              $4         [Optional] The Git provider name (falls back to APPLICATIONREPOSITORYPROVIDER).
#:              $5         [Optional] The workspace or repository owner name (falls back to APPLICATIONREPOSITORYOWNER).
#:              $6         [Optional] The repository authentication username (falls back to APPLICATIONREPOSITORYUSERNAME).
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/services/git/${repository_provider}/PushToRepository.sh
#:              - External binaries: cat, echo, grep, cut
#:              Exit Codes:
#:              0          Repository push delegated and completed cleanly by provider sub-driver
#:              1          Missing arguments, invalid directory, layout faults, missing/non-executable sub-driver, or push failure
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

# Resolve the toolkit root directory from the server tracking file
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

set +e
source_directory="${1}"
repository_name="${2}"
repository_branch="${3:-main}"
repository_provider="${4:-$("${extract_config_value_script}" 'APPLICATIONREPOSITORYPROVIDER')}"
repository_owner="${5:-$("${extract_config_value_script}" 'APPLICATIONREPOSITORYOWNER')}"
repository_username="${6:-$("${extract_config_value_script}" 'APPLICATIONREPOSITORYUSERNAME')}"
set -e

# Verify that all required values are set from either arguments or config
if [ -z "${source_directory}" ] || [ -z "${repository_name}" ] || [ -z "${repository_branch}" ] || [ -z "${repository_provider}" ] || [ -z "${repository_owner}" ] || [ -z "${repository_username}" ]
then
	"${ECHO}" "Error: Source directory, repository name, branch, provider, owner, or username could not be determined from arguments or config." >&2
	"${ECHO}" "Usage: $0 <source_directory> <repository_name> [repository_branch] [repository_provider] [repository_owner] [repository_username]" >&2
	exit 1
fi

if [ ! -d "${source_directory}" ]
then
	"${ECHO}" "Error: Source directory not found at ${source_directory}." >&2
	exit 1
fi

push_to_repository_script="${HOME}/services/git/${repository_provider}/PushToRepository.sh"
# Verify provider sub-driver script exists and is executable before delegating
provider_script="${push_to_repository_script}"

if [ ! -f "${provider_script}" ]
then
	"${ECHO}" "Error: Git provider script not found at ${provider_script}" >&2
	exit 1
fi

if [ ! -x "${provider_script}" ]
then
	"${ECHO}" "Error: Git provider script at ${provider_script} is not executable." >&2
	exit 1
fi

# Delegate push operation to the provider-specific sub-driver
set +e
"${provider_script}" "${source_directory}" "${repository_name}" "${repository_branch}" "${repository_owner}" "${repository_username}"
exit_code="$?"
set -e

if [ "${exit_code}" -ne 0 ]
then
	"${ECHO}" "Error: ${provider_script} exited with error code ${exit_code}." >&2
	exit 1
fi

exit 0
