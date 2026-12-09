#!/bin/sh
#: Name:        EnforceEngineType.sh
#: Purpose:     This will set the engine type to INNODB for all tables in the mariadb database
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

if [ -r /home/homedir.dat ]
then
        HOME="$(cat /home/homedir.dat)"
        [ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

        if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
        then
                "${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
                exit 0
        fi
fi

connect_to_my_sqldb_script="${HOME}/utilities/remote/ConnectToMySQLDB.sh"

tables="$("${connect_to_my_sqldb_script}" "show tables" "yes" "no")"

for table in ${tables}
do
        # 1. Try converting directly with session primary-key requirement and strict sql_mode relaxed
        if ! "${connect_to_my_sqldb_script}" "SET SESSION sql_mode=''; SET SESSION sql_require_primary_key=0; ALTER TABLE \`${table}\` ENGINE = INNODB;" "no" "no" 2>/dev/null
        then
                # 2. Fallback for DBaaS users without SESSION_VARIABLES_ADMIN: add a surrogate primary key and retry
                if ! "${connect_to_my_sqldb_script}" "SET SESSION sql_mode=''; ALTER TABLE \`${table}\` ADD COLUMN \`adt_pk_id\` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY FIRST, ENGINE = INNODB;" "no" "no"
                then
                        "${ECHO}" "WARNING: Failed to convert table '${table}' to INNODB (skipping)" >&2
                fi
        fi
done
