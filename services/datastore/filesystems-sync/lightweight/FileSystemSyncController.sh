#!/bin/sh
#: Name:        FileSystemSyncController.sh
#: Purpose:     This is the lighweight way of syncing to filesystems. It is less resource
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       FileSystemSyncController.sh [options]
#:              FileSystemSyncController.sh [-h|--help]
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
delete_from_datastore_script="${HOME}/services/datastore/operations/DeleteFromDatastore.sh"
put_to_datastore_script="${HOME}/services/datastore/operations/PutToDatastore.sh"

set -x

active_directory="${1}"
bucket_type="${2}"

if [ ! -d ${active_directory} ]
then
	"${MKDIR}" ${active_directory}
	"${sync_from_datastore_script}" "${bucket_type}" "root" "${active_directory}"
fi

if [ ! -d ${HOME}/runtime/datastore_workarea/${bucket_type} ]
then
	"${MKDIR}" -p ${HOME}/runtime/datastore_workarea/${bucket_type}
else
	"${RM}" -r ${HOME}/runtime/datastore_workarea/${bucket_type}/*
fi

if [ ! -f ${HOME}/runtime/datastore_workarea/${bucket_type}/incoming_records_index.dat ]
then
	"${ECHO}" "0" > ${HOME}/runtime/datastore_workarea/${bucket_type}/incoming_records_index.dat
fi

delete_marked_files()
{
	for deleted_file in $("${FIND}" ${active_directory} | "${GREP}" '\.delete_me$')
	do
		marker_file="${deleted_file}"
		real_file="$(${ECHO} ${marker_file} | ${SED} 's:\.delete_me::g')"

		if [ -f ${marker_file} ]
		then
			"${RM}" ${marker_file}
		fi

		if [ -f ${real_file} ]
		then
			"${TOUCH}" ${real_file}.cleaningup
		fi

		if [ -f ${real_file} ]
		then
			"${RM}" ${real_file}
		fi

		if [ -f ${real_file}.cleaningup ]
		then
			"${RM}" ${real_file}.cleaningup
		fi

		"${SLEEP}" 22

		datastore_marker_file="$(${ECHO} ${marker_file} | ${SED} -e "s:${active_directory}/::g")"
		datastore_real_file="$(${ECHO} ${real_file} | ${SED} -e "s:${active_directory}/::g" -e 's/\.delete_me//g')"
		"${delete_from_datastore_script}" "${bucket_type}" "${datastore_marker_file}" "local"
		"${delete_from_datastore_script}" "${bucket_type}" "${datastore_real_file}" "local"
	done
}

update_to_and_from_datastore()
{
	while [ 1 ]
	do
		"${SLEEP}" 10
		if [ -f ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log ]
		then
			"${UNIQ}" ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log  > ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log.$$
			"${MV}" ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log.$$ ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log
			total_no_records="$(${WC} -l ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log | ${AWK} '{print $1}')"
			processed_no_records="$(${CAT} ${HOME}/runtime/datastore_workarea/${bucket_type}/incoming_records_index.dat)"
			to_process_no_records="$((total_no_records - processed_no_records))"

			if [ "${total_no_records}" != "${processed_no_records}" ]
			then
				"${HEAD}" -${total_no_records} ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log  | "${TAIL}" -${to_process_no_records} > ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log.$$
				"${ECHO}" "${total_no_records}" > ${HOME}/runtime/datastore_workarea/${bucket_type}/incoming_records_index.dat

				"${CAT}" ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log.$$ | while read file_to_add place_to_put
				do
					"${put_to_datastore_script}" "${bucket_type}" "${file_to_add}" "${place_to_put}" "local" "no"
				done
			fi

			if [ -f ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log.$$ ]
			then
				"${RM}" ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log.$$
			fi
		fi

		"${sync_from_datastore_script}" "${bucket_type}" "root" "${active_directory}"

		if [ "$(${FIND} ${active_directory} | ${GREP} '\.delete_me$')" != "" ]
		then
			delete_marked_files &
		fi

		if [ -d ${active_directory} ]
		then
			"${FIND}" ${active_directory} -type d -empty -delete
			"${FIND}" ${active_directory} -type f -print0 | "${XARGS}" -0 chattr -i
		fi
	done
}

update_to_and_from_datastore &

"${INOTIFYWAIT}" -q -m -r -e delete,modify,create ${active_directory} | while read DIRECTORY EVENT FILE
do
	if [ "$(${ECHO} ${FILE} | ${GREP}  -E '[0-9]{9,}$')" != "" ]
	then
		"${SLEEP}" 5
		"${RM}" ${DIRECTORY}${FILE}
	fi

	if [ -f ${DIRECTORY}${FILE} ] && ( [ "$(${ECHO} ${FILE} | ${GREP} "^\.")" = "" ] && [ "$(${ECHO} ${FILE} | ${GREP} ".swp$")" = "" ] && [ "$(${ECHO} ${FILE} | ${GREP} '\~$')" = "" ] && [ "$("${ECHO}" ${FILE} | "${GREP}" '\~.delete_me$')" = "" ] && [ "$("${ECHO}" ${FILE} | "${GREP}"  -E '\.[a-z0-9]{8,}\.partial$')" = "" ] && [ "$("${ECHO}" ${FILE} | "${GREP}"  -E '[0-9]{9,}$')" = "" ] && [ "$("${ECHO}" ${FILE} | "${GREP}"  'cleaningup')" = "" ] ) || [ "${EVENT}" = "DELETE" ]
	then
		case ${EVENT} in
			MODIFY*)
				file_for_processing="${DIRECTORY}${FILE}"
				if [ "$(${ECHO} ${file_for_processing} | ${FGREP} -o '/' | "${WC}" -l)" -gt "4" ]
				then
					place_to_put="$(${ECHO} ${file_for_processing} | ${SED} 's:/[^/]*$::' | "${SED}" "s:${active_directory}/::g")"
				else
					place_to_put="root"
				fi

				"${CHATTR}" +i ${file_for_processing}
				"${ECHO}" "${file_for_processing} ${place_to_put}" >> ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log
				;;
			CREATE*)
				file_for_processing="${DIRECTORY}${FILE}"
				if [ "$(${ECHO} ${file_for_processing} | ${FGREP} -o '/' | "${WC}" -l)" -gt "4" ]
				then
					place_to_put="$(${ECHO} ${file_for_processing} | ${SED} 's:/[^/]*$::' | "${SED}" "s:${active_directory}/::g")"
				else
					place_to_put="root"
				fi
				"${ECHO}" "${file_for_processing} ${place_to_put}" >> ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log
				;;
			DELETE*)
				file_for_deleting="${DIRECTORY}${FILE}"
				if [ ! -d ${file_for_deleting} ]  && [ ! -f ${file_for_deleting}.cleaningup ]
				then
					if [ "$(${ECHO} ${file_for_deleting} | ${FGREP} -o '/' | "${WC}" -l)" -gt "4" ]
					then
						place_to_put="$(${ECHO} ${file_for_deleting} | ${SED} 's:/[^/]*$::' | "${SED}" "s:${active_directory}/::g")"
					else
						place_to_put="root"
					fi

					if [ ! -f ${file_for_deleting}.delete_me ] && [ "$(${ECHO} ${file_for_deleting} | ${GREP} '\.delete_me')" = "" ]
					then
						if [ "${place_to_put}" != "root" ] && [ ! -d ${active_directory}/${place_to_put} ]
						then
							"${MKDIR}" -p ${active_directory}/${place_to_put}
						fi

						"${TOUCH}" ${file_for_deleting}.delete_me
						"${ECHO}" "${file_for_deleting}.delete_me ${place_to_put}" >> ${HOME}/runtime/datastore_workarea/${bucket_type}/additions_to_perform.log

					fi
				fi
				;;
		esac
	fi
done
