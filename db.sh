#!/bin/sh
#: Name:        db.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (db.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       db.sh [options]
#:              db.sh [-h|--help]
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

fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"
super_script="${HOME}/utilities/security/Super.sh"
super_script_2="${HOME}/super/Super.sh"
store_config_value_script="${HOME}/utilities/config/StoreConfigValue.sh"
get_ip_script="${HOME}/utilities/processing/GetIP.sh"
get_public_ip_script="${HOME}/utilities/processing/GetPublicIP.sh"
enforce_permissions_script="${HOME}/utilities/security/EnforcePermissions.sh"
initialise_datastore_settings_script="${HOME}/services/datastore/InitialiseDatastoreSettings.sh"
extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
file_system_sync_controller_script="${HOME}/services/datastore/filesystems-sync/lightweight/FileSystemSyncController.sh"
activate_config_datastore_heavyweight_script="${HOME}/services/datastore/config/ActivateConfigDatastoreHeavyweight.sh"
setup_firewall_script="${HOME}/services/security/firewall/SetupFirewall.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"
initialise_database_script="${HOME}/services/database/InitialiseDatabase.sh"
verify_application_db_installation_script="${HOME}/application/db/VerifyApplicationDBInstallation.sh"
install_application_db_script="${HOME}/application/InstallApplicationDB.sh"
adjust_credentials_for_region_script="${HOME}/services/database/dbaas/AdjustCredentialsForRegion.sh"
initialise_cron_script="${HOME}/services/cron/InitialiseCron.sh"
update_i_ps_script="${HOME}/utilities/processing/UpdateIPs.sh"
cleanup_after_build_script="${HOME}/utilities/housekeeping/CleanupAfterBuild.sh"

set -x

#Get ourselves orientated so that we know where our home is
USER_HOME="$(${AWK} -F: '{ print $1}' /etc/passwd | "${GREP}" "X*X")"
"${ECHO}" 'export HOME="/home/'${USER_HOME}'"' >> /home/${USER_HOME}/.bashrc
"${CHMOD}" 644 /home/${USER_HOME}/.bashrc
"${CHOWN}" ${USER_HOME}:root /home/${USER_HOME}/.bashrc

SERVER_USER="$("${extract_config_value_script}" 'SERVERUSER')"

#comment/amend as you desire
#if [ ! -f /root/.vimrc-adt ]
#then
#	"${ECHO}" "
#	color elflord
#	set clipboard=unnamedplus
#	set mouse=r
#	syntax on
#	filetype indent on
#	set smartindent
#	set nobackup
#	set fo-=or
#	autocmd BufRead,BufWritePre *.sh normal gg=G " > /root/.vimrc-adt
#
#	"${ECHO}" "alias vim='/usr/bin/vim -u /root/.vimrc-adt'" >> /root/.bashrc
#	"${ECHO}" "alias vi='/usr/bin/vim -u /root/.vimrc-adt'" >> /root/.bashrc
#fi

#comment/amend as you desire
if [ ! -f /root/.vimrc-adt ]
then
	"${ECHO}" "
colorscheme elflord
syntax on
filetype plugin indent on

set autoindent
set clipboard=unnamedplus
set mouse=r
set nobackup
set formatoptions-=or

" Chromebook-friendly paste mode (\p in Normal mode, auto-resets on Esc)
nnoremap <leader>p :set paste<CR>i
augroup PasteAutoOff
    autocmd!
    autocmd InsertLeave * set nopaste
augroup END " > /root/.vimrc-adt

	"${ECHO}" "alias vim='/usr/bin/vim -u /root/.vimrc-adt'" >> /root/.bashrc
	"${ECHO}" "alias vi='/usr/bin/vim -u /root/.vimrc-adt'" >> /root/.bashrc
fi



#Set the intialial permissions for the build
"${FIND}" "${HOME}" -not -path '*/\.*' -type d -print0 | "${XARGS}" -0 chmod 0755 # for directories
"${FIND}" "${HOME}" -not -path '*/\.*' -type f -print0 | "${XARGS}" -0 chmod 0500 # for files
"${CHOWN}" ${SERVER_USER}:root ${HOME}/.ssh
"${CHMOD}" 750 ${HOME}/.ssh

printf '%s\n' 'export HOME=$(/bin/cat /home/homedir.dat) && /bin/sh "$@"' > "${RUN}"
"${CHOWN}" ${SERVER_USER}:root "${RUN}"
"${CHMOD}" 750 "${RUN}"

#First value wins: “The addition of Include /etc/ssh/sshd_config.d/*.conf at the top of the /etc/ssh/sshd_config combined with 'first value wins'”, as noted by ServerFault. Because the included drop-in files are read first, any setting you declare inside sshd_config.d/*.conf takes precedence over the identical setting later down in the main sshd_config file.

"${ECHO}" "PasswordAuthentication no
PermitRootLogin no
KbdInteractiveAuthentication no
AddressFamily inet
LoginGraceTime 60
StrictModes yes
MaxAuthTries 3
MaxSessions 10
PubkeyAuthentication yes
PermitEmptyPasswords no
KerberosAuthentication no
GSSAPIAuthentication no
UsePAM yes
X11Forwarding no" >> /etc/ssh/sshd_config.d/99-hardening.conf

"${run_service_command_script}" "ssh" restart

"${SED}" -i "s/managed=false/managed=true/" /etc/NetworkManager/NetworkManager.conf
"${ECHO}" "[keyfile]
unmanaged-devices=none" > /usr/lib/NetworkManager/conf.d/10-globally-managed-devices.conf
"${run_service_command_script}" NetworkManager restart

if [ ! -d ${HOME}/logs/initialbuild ]
then
	"${MKDIR}" -p ${HOME}/logs/initialbuild
fi

if [ ! -d ${HOME}/super ]
then
	"${MKDIR}" ${HOME}/super
fi

if [ ! -d ${HOME}/.ssh ]
then
	"${MKDIR}" ${HOME}/.ssh
	"${CHMOD}" 700 ${HOME}/.ssh
fi

if [ ! -d ${HOME}/runtime ]
then
	"${MKDIR}" -p ${HOME}/runtime
	"${CHOWN}" ${SERVER_USER}:${SERVER_USER} ${HOME}/runtime
	"${CHMOD}" 755 ${HOME}/runtime
fi

SERVER_USER="$("${extract_config_value_script}" 'SERVERUSER')"

"${MV}" "${super_script}" ${HOME}/super
"${CHMOD}" 400 "${super_script_2}"

out_file="initialbuild/database-build-out-$(${DATE} | ${SED} 's/ //g')"
exec 1>>${HOME}/logs/${out_file}
err_file="initialbuild/database-build-err-$(${DATE} | ${SED} 's/ //g')"
exec 2>>${HOME}/logs/${err_file}

"${SSHD}" -T >  ${HOME}/logs/initialbuild/sshd-initial-settings.log

BUILD_ARCHIVE_CHOICE="$("${extract_config_value_script}" 'BUILDARCHIVECHOICE')"
GIT_USER="$("${extract_config_value_script}" 'GITUSER' | "${SED}" 's/#/ /g')"
GIT_EMAIL_ADDRESS="$("${extract_config_value_script}" 'GITEMAILADDRESS')"
BUILDOS="$("${extract_config_value_script}" 'BUILDOS')"
MULTI_REGION="$("${extract_config_value_script}" 'MULTIREGION')"
PRIMARY_REGION="$("${extract_config_value_script}" 'PRIMARYREGION')"
DB_INSTALL_MODE="$("${extract_config_value_script}" 'DBINSTALLMODE')"

#Initialise Git
"${GIT}" config --global user.name "${GIT_USER}"
"${GIT}" config --global user.email ${GIT_EMAIL_ADDRESS}
"${GIT}" config --global init.defaultBranch main
"${GIT}" config --global pull.rebase false

"${store_config_value_script}" 'IPMASK' "$("${get_ip_script}" | ${GREP} -oE '[0-9]{1,3}\.[0-9]{1,3}' | "${HEAD}" -1).%.%"
"${store_config_value_script}" 'MYIP' "$("${get_ip_script}")"
"${store_config_value_script}" 'MYPUBLICIP' "$("${get_public_ip_script}")"

cd ${HOME}

"${RUN}" "${enforce_permissions_script}"

"${ECHO}" "${0} Installing Datastore tools"
"${initialise_datastore_settings_script}"

"${ECHO}" "${0} Activating datastore configuration protocol"
if [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')" = "lightweight" ]
then
	"${file_system_sync_controller_script}" "/var/lib/adt-config" "config" &
elif [ "$("${extract_build_style_values_script}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')" = "heavyweight" ]
then
	"${activate_config_datastore_heavyweight_script}" &
fi

"${ECHO}" "${0} Setting up firewall"
"${setup_firewall_script}"

cd ${HOME}

count="0"
while [ ! -f ${HOME}/runtime/DATABASE_SYSTEM_INSTALLED ] && [ "${count}" -lt "71" ]
do
	"${SLEEP}" 2
	count="$((count + 1))"
done

if [ "${count}" = "71" ]
then
	"${send_email_script}" "A DATABASE DID NOT INSTALL" "The database server ran out of time to install" "ERROR"
fi

if ( [ "${MULTI_REGION}" = "0" ] || ( [ "${MULTI_REGION}" = "1" ] && [ "${PRIMARY_REGION}" = "1" ] ) ) &&  [ "${DB_INSTALL_MODE}" != "2" ]
then
	#"${ECHO}" "${0} Initialising Database"
	#"${initialise_database_script}"
:
	#...and install the application
#	if [ "${BUILD_ARCHIVE_CHOICE}" != "virgin" ]
#	then
#		"${ECHO}" "${0} Installing bespoke application"
#		count="0"
#		while [ "$("${verify_application_db_installation_script}")" = "0" ] && [ "${count}" -lt "5" ]
#		do
#			"${install_application_db_script}"
#			count="$((count + 1))"
#		done
#		if [ "${count}" = "5" ]
#		then
#			"${send_email_script}" "APPLICATION INSTALLATION FAILED" "I have not been able to successfully install your application database" "ERROR"
#			exit
#		fi
#	fi
elif [ "${MULTI_REGION}" = "1" ] && [ "${PRIMARY_REGION}" = "0" ]
then
	"${adjust_credentials_for_region_script}"
fi

# Configure the crontab
"${initialise_cron_script}"

"${update_i_ps_script}"
"${cleanup_after_build_script}"
"${send_email_script}" "A DATABASE HAS BEEN SUCCESSFULLY BUILT" "A Database has been successfully built and primed as is rebooting ready for use" "INFO"
"${TOUCH}" ${HOME}/runtime/DONT_MESS_WITH_THESE_FILES-SYSTEM_BREAK
"${TOUCH}" ${HOME}/runtime/DATABASE_READY

#${HOME}/utilities/security/EnforcePermissions.sh &
