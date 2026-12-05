#!/bin/sh
#: Name:        EnforceEngineType.sh
#: Purpose:     This will insure that the INNODB database is set for MySQL
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       EnforceEngineType.sh [options]
#:              EnforceEngineType.sh [-h|--help]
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

environment_script="${HOME}/utilities/config/Environment.sh"
connect_to_my_sqldb_script="${HOME}/utilities/remote/ConnectToMySQLDB.sh"

HOME="$(cat /home/homedir.dat)"
[ -r "${environment_script}" ] && . "${environment_script}"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

#Make absolutely certain we are all on INNODB
tables="$("${connect_to_my_sqldb_script}" "show tables" "yes" "no")"

for table in ${tables}
do
	"${connect_to_my_sqldb_script}" "ALTER TABLE ${table} ENGINE = INNODB;" "no" "no"
done
