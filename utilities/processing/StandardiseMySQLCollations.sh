#!/bin/sh
#: Name:        StandardiseMySQLCollations.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (StandardiseMySQLCollations.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       StandardiseMySQLCollations.sh [options]
#:              StandardiseMySQLCollations.sh [-h|--help]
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

collations="$(${GREP} -o "COLLATE=.*" ${1} | ${GREP} '^[^\s]*' | "${CUT}" -d' ' -f1 | "${SED}" 's/;$//g' | "${SORT}" -u | "${UNIQ}")"

for collation in ${collations}
do
	"${SED}" -i "s/${collation}/COLLATE=utf8mb4_unicode_ci/g" $1
done

charsets="$(${GREP} -o "CHARSET=.* " ${1} | ${CUT} -d ' ' -f1 | "${SORT}" -u | "${UNIQ}")"

for charset in ${charsets}
do
	"${SED}" -i "s/${charset}/CHARSET=utf8mb4/g" $1
done
