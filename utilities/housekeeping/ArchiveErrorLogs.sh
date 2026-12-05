#!/bin/sh
#: Name:        ArchiveErrorLogs.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (ArchiveErrorLogs.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ArchiveErrorLogs.sh [options]
#:              ArchiveErrorLogs.sh [-h|--help]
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

current_day="$(${DATE} +%d)"
current_month="$(${DATE} +%m | ${SED} 's/^0//g')"
current_year="$(${DATE} +%y)"
archive_day="$((current_day - 1))"
archive_date="archive-${archive_day}-${current_month}-${current_year}"

if [ ! -d ${HOME}/logs/archives/${archive_date} ]
then
	"${MKDIR}" -p ${HOME}/logs/archives/${archive_date}
fi

cd ${HOME}/logs
"${TAR}" cvfz ${HOME}/logs/archives/${archive_date}/archive.tar.gz --exclude "./archives" .

if [ ! -d ${HOME}/runtime/logging_archive_workarea ]
then
	"${MKDIR}" -p ${HOME}/runtime/logging_archive_workarea
fi

if [ "$?" = "0" ]
then
	"${MV}" ${HOME}/logs/archives ${HOME}/runtime/logging_archive_workarea
	"${RM}" -r ${HOME}/logs/*
	"${MV}" ${HOME}/runtime/logging_archive_workarea/archives ${HOME}/logs/
fi
