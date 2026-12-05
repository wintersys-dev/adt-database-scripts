#!/bin/sh
#: Name:        GetProviderURL.sh
#: Purpose:     Resolves and executes the provider-specific GitProviderURL.sh sub-driver to retrieve the repository URL.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       GetProviderURL.sh
#:              GetProviderURL.sh [-h|--help]
#:              Environment:
#:              HOME                 Resolved automatically from /home/homedir.dat
#:              repository_provider  Target Git provider directory name (e.g., github, gitlab, bitbucket)
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/services/git/${repository_provider}/GitProviderURL.sh
#:              - External binaries: cat, echo, grep, cut
#:              Exit Codes:
#:              0          Provider sub-driver executed successfully
#:              1          Missing /home/homedir.dat, missing or non-executable sub-driver, or sub-driver failure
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
get_provider_url_script="${HOME}/services/git/${repository_provider}/GetProviderURL.sh"

repository_provider="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYPROVIDER')"

# Verify provider sub-driver script exists and is executable before delegating
provider_script="${get_provider_url_script}"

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

# Delegate clone operation to the provider-specific sub-driver
set +e
"${provider_script}"
exit_code="$?"
set -e

if [ "${exit_code}" -ne 0 ]
then
	"${ECHO}" "Error: ${provider_script} exited with error code ${exit_code}." >&2
	exit 1
fi

exit 0
