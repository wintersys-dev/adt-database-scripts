#!/bin/sh
#: Name:        EnforceEngineType.sh
#: Purpose:     This will set the engine type to INNODB for all tables in the mysql database
#: Author:      Peter Winter
#: Date:        26/12/2026
#: Version:     1.2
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
# along with The Wintersys Agile Deployment Toolkit.  If not, see <http://gnu.org>.
############################################################################
set -eu

if [ -r /home/homedir.dat ]
then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
elif [ -r /home/buildhome.dat ]
then
	HOME="$("${CAT:-cat}" /home/buildhome.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
else
	HOME="/root"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

connect_to_my_sqldb_script="${HOME}/utilities/remote/ConnectToMySQLDB.sh"

tables="$("${connect_to_my_sqldb_script}" "SHOW TABLES" "yes" "no")"

for table in ${tables}
do
	sql_query="$("${PRINTF:-printf}" 'ALTER TABLE `%s` ENGINE = INNODB;' "${table}")"
	if ! "${connect_to_my_sqldb_script}" "${sql_query}" no no 2>/dev/null
	then
		auto_col="$("${connect_to_my_sqldb_script}" "SELECT COLUMN_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = '${table}' AND EXTRA LIKE '%auto_increment%' LIMIT 1;" "yes" "no" 2>/dev/null || true)"
		if [ -n "${auto_col}" ]
		then
			sql_query="$("${PRINTF:-printf}" 'ALTER TABLE `%s` ADD PRIMARY KEY (`%s`), ENGINE = INNODB;' "${table}" "${auto_col}")"
		else
			sql_query="$("${PRINTF:-printf}" 'ALTER TABLE `%s` ADD COLUMN `adt_pk_id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY FIRST, ENGINE = INNODB;' "${table}")"
		fi
		if ! "${connect_to_my_sqldb_script}" "${sql_query}" no no
		then
			"${PRINTF:-printf}" "WARNING: Failed to convert table '%s' to INNODB (skipping)\n" "${table}" >&2
		fi
	fi
done

