#!/bin/sh
#: Name:        ProcessOutgoingFilesystemUpdates.sh
#: Purpose:     When we find that there are updates to the filesystem of our current
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ProcessOutgoingFilesystemUpdates.sh [options]
#:              ProcessOutgoingFilesystemUpdates.sh [-h|--help]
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

get_ip_script="${HOME}/utilities/processing/GetIP.sh"
extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
put_to_datastore_script="${HOME}/services/datastore/operations/PutToDatastore.sh"

target_directory="${1}"
bucket_type="${2}"

machine_ip="$("${get_ip_script}")"
WEBSITE_URL="$("${extract_config_value_script}" 'WEBSITEURL')"
processing_time="$(${DATE} +%s)"

if [ "$("${check_config_value_script}" PERSISTASSETSTODATASTORE:1)" = "1" ]  || [ "$("${check_config_value_script}" PERSISTASSETSTODATASTORE:2)" = "1" ]
then
	exclude_list="$(${MOUNT} | ${GREP} -Eo "${target_directory}.* " | ${AWK} '{print $1}' | "${TR}" '\n' ' ' | "${SED}" 's;'${target_directory}'/;;g')"
fi

exclude_command="--exclude-from ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/exclusion_list.dat"

first_run="0"
if [ ! -d ${target_directory}1 ]
then
	first_run="1"
fi

additions_command='cd '${target_directory}' ; /usr/bin/rsync -ri --dry-run --ignore-existing '${exclude_command}'  '${target_directory}'/ '${target_directory}'1/ | /bin/grep -v "skipping non-regular file" | /usr/bin/cut -d" " -f2 | /bin/sed -e "s;^;\./;g" -e "/.*\/$/d" | /usr/bin/cpio -pdmvu '${target_directory}'1 2>&1 | /bin/grep "^/"  | /bin/sed "s;'${target_directory}'1/;;g" | /usr/bin/tr " " "\\n"'
modifieds_command='cd '${target_directory}'1 ; /usr/bin/rsync -ri --dry-run --checksum '${exclude_command}' '${target_directory}'/ '${target_directory}'1/ | /bin/grep -v "skipping non-regular file" | /usr/bin/cut -d" " -f2 | /bin/sed -e "s;^;\./;g" -e  "/.*\/$/d" | /usr/bin/cpio -pdmvu '${target_directory}'1 2>&1 | /bin/grep "^/" | /bin/sed "s;'${target_directory}'1/;;g" | /usr/bin/tr " " "\\n"'
additions=""
additions=$(eval ${additions_command})
modifieds=$(eval ${modifieds_command})
additions="${additions} ${modifieds}"

if [ "${first_run}" = "1" ]
then
	exit
fi

"${TOUCH}" ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.log

for file in ${additions}
do
	"${ECHO}" "${target_directory}/${file}" | "${SED}" 's:/\./:/:g' >> ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.log
	"${ECHO}" "${target_directory}1/${file}" | "${SED}" 's:/\./:/:g' >> ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.log
done

if [ -s ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.log ]
then
	"${TAR}" cfzp ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.tar.gz -T ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.log  --same-owner --same-permissions
fi

"${RM}" ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.log

"${RM}" ${target_dirctory}1/webroot_sync_timestamp.del 2>/dev/null

time_deletions_processed="$(${DATE} +%s)"
"${ECHO}" "${time_deletions_processed}" > ${target_dirctory}1/webroot_sync_timestamp.del

deletes_command='/usr/bin/rsync --dry-run -vr '${exclude_command}' '${target_directory}'1/ '${target_directory}' 2>&1 | /bin/sed -e "/^$/d" -e  "/.*\/$/d" | /usr/bin/tail -n +2 | /usr/bin/head -n -2 | /usr/bin/tr " " "\\n" '
deletes=$(eval ${deletes_command})

for file in ${deletes}
do
	if [ -f ${target_directory}1/${file} ]
	then
		"${ECHO}" "${target_directory}/${file}"  >> ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/deletions/deletions.${machine_ip}-${processing_time}-.log
		"${ECHO}" "${target_directory}1/${file}" >> ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/deletions/deletions.${machine_ip}-${processing_time}-.log
		"${RM}" ${target_directory}1/${file}
	fi
done

"${FIND}" ${target_directory} -type d -empty -delete
"${FIND}" ${target_directory}1 -type d -empty -delete

rnd="$(${SHUF} -i1-10000 -n1)"

if [ -f ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.tar.gz ]
then
	"${put_to_datastore_script}"  "${bucket_type}" "${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.tar.gz" "filesystem-sync/${bucket_type}/additions" "distributed" "no" "${target_directory}"
	"${MV}" ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-.tar.gz ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-${rnd}.tar.gz
	"${put_to_datastore_script}"  "${bucket_type}"  "${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/additions/additions.${machine_ip}-${processing_time}-${rnd}.tar.gz" "filesystem-sync/${bucket_type}/historical/additions" "distributed" "no" "${target_directory}"
fi

if [ -f ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/deletions/deletions.${machine_ip}-${processing_time}-.log ]
then
	"${put_to_datastore_script}"   "${bucket_type}"  "${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/deletions/deletions.${machine_ip}-${processing_time}-.log" "filesystem-sync/${bucket_type}/deletions" "distributed" "no" "${target_directory}"
	"${MV}" ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/deletions/deletions.${machine_ip}-${processing_time}-.log ${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/deletions/deletions.${machine_ip}-${processing_time}-${rnd}.log
	"${put_to_datastore_script}"   "${bucket_type}" "${HOME}/runtime/filesystem_sync/${bucket_type}/outgoing/deletions/deletions.${machine_ip}-${processing_time}-${rnd}.log" "filesystem-sync/${bucket_type}/historical/deletions" "distributed" "no" "${target_directory}"
fi
