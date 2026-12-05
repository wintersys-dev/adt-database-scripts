#!/bin/sh
#: Name:        ActivateConfigDatastoreHeavyweight.sh
#: Purpose:     This is called from cron to initiate heavyweight syncing for the config
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ActivateConfigDatastoreHeavyweight.sh [options]
#:              ActivateConfigDatastoreHeavyweight.sh [-h|--help]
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

sync_from_datastore_script="${HOME}/services/datastore/operations/SyncFromDatastore.sh"
list_from_datastore_script="${HOME}/services/datastore/operations/ListFromDatastore.sh"
file_systems_syncing_controller_script="${HOME}/services/datastore/filesystems-sync/heavyweight/FileSystemsSyncingController.sh"

if [ ! -d /var/lib/adt-config ]
then
	"${MKDIR}" /var/lib/adt-config
	"${sync_from_datastore_script}" "config" "root" "/var/lib/adt-config"

	while [ "$("${list_from_datastore_script}" "config" "INSTALLED_SUCCESSFULLY")" = "" ]
	do
		"${SLEEP}" 1
	done

	"${sync_from_datastore_script}" "config" "root" "/var/lib/adt-config"
fi

while [ 1 ]
do
	"${SLEEP}" 2 && "${file_systems_syncing_controller_script}" '2' '/var/lib/adt-config' 'config-sync'
	"${SLEEP}" 15 && "${file_systems_syncing_controller_script}" '15' '/var/lib/adt-config' 'config-sync'
	"${SLEEP}" 15 && "${file_systems_syncing_controller_script}" '30' '/var/lib/adt-config' 'config-sync'
	"${SLEEP}" 15 && "${file_systems_syncing_controller_script}" '45' '/var/lib/adt-config' 'config-sync'
done
