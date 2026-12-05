#!/bin/sh
#: Name:        CreateDBBaseline.sh
#: Purpose:     Exports the active database, strips custom branding, and pushes a clean baseline to Git.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       CreateDBBaseline.sh ["<baseline_name>"]
#:              CreateDBBaseline.sh [-h|--help]
#:              Parameters:
#:              $1         [Optional] Unique baseline identifier (prompts interactively if omitted)
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/services/git/ListRepository.sh
#:              - ${HOME}/services/git/CreateRepository.sh
#:              - ${HOME}/services/git/PushToRepository.sh
#:              - ${HOME}/services/database/BackupDatabase.sh
#:              - ${HOME}/application/branding/RemoveApplicationBranding.sh
#:              - External binaries: cat, echo, grep, cut, sed, awk, tr, mkdir, rm, sleep
#:              Exit Codes:
#:              0          Database baseline created and pushed to remote repository successfully
#:              1          Missing config/identifier, repository conflict, or backup/push failure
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
list_repository_script="${HOME}/services/git/ListRepository.sh"
create_repository_script="${HOME}/services/git/CreateRepository.sh"
backup_database_script="${HOME}/services/database/BackupDatabase.sh"
remove_application_branding_script="${HOME}/application/branding/RemoveApplicationBranding.sh"
push_to_repository_script="${HOME}/services/git/PushToRepository.sh"

# Extract database credentials
DB_U="$("${extract_config_value_script}" 'DBUSERNAME')"
DB_P="$("${extract_config_value_script}" 'DBPASSWORD')"
DB_N="$("${extract_config_value_script}" 'DBNAME')"
DB_PORT="$("${extract_config_value_script}" 'DBPORT')"

# Determine interactive vs. non-interactive baseline identifier
if [ -z "${1}" ]
then
	interactive_mode="1"
	application_type="$("${extract_config_value_script}" 'APPLICATION')"
	"${ECHO}" "Your application type is set to: ${application_type}"
	"${ECHO}" "Please make very sure this is correct for your application otherwise things will break."
	"${ECHO}" "Press <enter> when you are sure:"
	read -r dummy

	"${ECHO}" "Please enter a unique identifier for your baseline (target repo: <identifier>-db-baseline):"
	read -r baseline_name
else
	interactive_mode="0"
	baseline_name="${1}"
fi

if [ -z "${baseline_name}" ]
then
	"${ECHO}" "Error: Baseline identifier cannot be blank." >&2
	exit 1
fi

target_repo="${baseline_name}-db-baseline"
"${ECHO}" "Creating baseline of your database (${target_repo})..."

# Extract website and repository configuration values
WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
WEBSITE_DISPLAY_NAME="$("${extract_config_value_script}" 'WEBSITEDISPLAYNAME' | "${SED}" 's/_/ /g')"

WEBSITE_NAME="$(${ECHO} "${WEBSITE_URL}" | ${AWK} -F'.' '{print $2}')"
ROOT_DOMAIN="$(${ECHO} "${WEBSITE_URL}" | ${CUT} -d'.' -f2-)"
WEBSITE_DISPLAY_NAME_UPPER="$(${ECHO} "${WEBSITE_DISPLAY_NAME}" | ${SED} 's/_/ /g' | "${TR}" '[:lower:]' '[:upper:]')"
WEBSITE_DISPLAY_NAME_LOWER="$(${ECHO} "${WEBSITE_DISPLAY_NAME}" | ${SED} 's/_/ /g' | "${TR}" '[:upper:]' '[:lower:]')"

APPLICATION_REPOSITORY_PROVIDER="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYPROVIDER')"
APPLICATION_REPOSITORY_USERNAME="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYUSERNAME')"
APPLICATION_REPOSITORY_OWNER="$("${extract_config_value_script}" 'APPLICATIONREPOSITORYOWNER')"

# Prepare clean staging directory for the baseline dump
backup_dir="${HOME}/backups/${baseline_name}"
if [ ! -d "${backup_dir}" ]
then
	"${MKDIR}" -p "${backup_dir}"
fi

cd "${backup_dir}"

if [ -d "${HOME}/.git" ]
then
	"${RM}" -rf "${HOME}/.git"
fi

repo_status="$("${list_repository_script}" "${APPLICATION_REPOSITORY_PROVIDER}" "${APPLICATION_REPOSITORY_OWNER}" "${target_repo}" "${APPLICATION_REPOSITORY_USERNAME}")"
case "${repo_status}" in
	none)
		create_repo="0"
		if [ "${interactive_mode}" = "1" ]
		then
			"${ECHO}" "Repository (${target_repo}) not found. Do you want me to create one? (Y/y):"
			read -r response
			case "${response}" in
			[Yy])
				create_repo="1"
				;;
			*)
				"${ECHO}" "Aborting baseline creation."
				exit 0
				;;
		esac
	else
		create_repo="1"
	fi

	if [ "${create_repo}" = "1" ]
	then
		"${ECHO}" "Creating new repository (${target_repo})..."

		"${create_repository_script}" "${APPLICATION_REPOSITORY_PROVIDER}" "${APPLICATION_REPOSITORY_OWNER}" "${target_repo}"

		# Allow remote provider API propagation cooldown
		"${SLEEP}" 10

		verify_status="$("${list_repository_script}" "${APPLICATION_REPOSITORY_PROVIDER}" "${APPLICATION_REPOSITORY_OWNER}" "${target_repo}" "${APPLICATION_REPOSITORY_USERNAME}")"
		if [ "${verify_status}" = "empty" ]
		then
			"${ECHO}" "Repository (${target_repo}) successfully created."
			if [ "${interactive_mode}" = "1" ]
			then
				"${ECHO}" "Press <enter> to continue:"
				read -r dummy
			fi
		else
			"${ECHO}" "Error: Repository (${target_repo}) was not created or is unreachable. Exiting." >&2
			exit 1
		fi
	fi
	;;
	empty)
		"${ECHO}" "Suitable empty repository (${target_repo}) found."
		if [ "${interactive_mode}" = "1" ]
		then
			"${ECHO}" "Press <enter> to continue:"
			read -r dummy
		fi
		;;
	full)
		"${ECHO}" "Error: Repository (${target_repo}) already exists and is not empty. Please empty, delete, or rename it before rerunning." >&2
		exit 1
		;;
	*)
		"${ECHO}" "Error: Unexpected repository status (${repo_status}) returned for ${target_repo}." >&2
		exit 1
		;;
esac

"${backup_database_script}"
"${remove_application_branding_script}"

set +e
"${push_to_repository_script}" "${backup_dir}" "${target_repo}" "main" "${APPLICATION_REPOSITORY_PROVIDER}" "${APPLICATION_REPOSITORY_OWNER}" "${APPLICATION_REPOSITORY_USERNAME}"
error_code="$?"
set -e

# Clean up temporary staging workspace
cd "${HOME}"
if [ -d "${backup_dir}" ]
then
	"${RM}" -rf "${backup_dir}"
fi

if [ "${error_code}" -ne 0 ]
then
	"${ECHO}" "Error: Failed to push baseline to ${target_repo}. Verify your application repository authorisation token." >&2
	exit 1
fi

"${ECHO}" ""
"${ECHO}" "========================================================================================================================================="
"${ECHO}" "Baseline complete. Verify repository ${target_repo} on ${APPLICATION_REPOSITORY_PROVIDER} for user: ${APPLICATION_REPOSITORY_USERNAME}"
"${ECHO}" "========================================================================================================================================="

exit 0
