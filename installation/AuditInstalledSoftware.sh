#!/bin/sh
#: Name:        AuditInstalledSoftware.sh
#: Path:        installation/AuditInstalledSoftware.sh
#: Purpose:     Audits live database, firewall, and datastore binaries on the target server
#:              and writes exact marker files to ${HOME}/runtime/installedsoftware/.
#: Author:      Peter Winter
#: Date:        30/12/2026
#: Version:     1.2
#:
#: Usage:       AuditInstalledSoftware.sh [-h|--help]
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
###################################################################################
set -eu
umask 022

if [ -r /home/homedir.dat ]; then
	HOME="$("${CAT:-cat}" /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
elif [ -r /home/buildhome.dat ]; then
	HOME="$("${CAT:-cat}" /home/buildhome.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
else
	HOME="/root"
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

MARKER_DIR="${HOME}/runtime/installedsoftware"
"${MKDIR:-mkdir}" -p "${MARKER_DIR}"

mark_installed() {
	MARKER="$1"
	[ -n "${MARKER}" ] && "${TOUCH:-touch}" "${MARKER_DIR}/${MARKER}"
}

# 1. Audit firewall binaries
if command -v ufw >/dev/null 2>&1 || [ -x /usr/sbin/ufw ]; then
	mark_installed "InstallUFW.sh"
fi

if command -v iptables >/dev/null 2>&1 || [ -x /usr/sbin/iptables ]; then
	mark_installed "InstallIPTables.sh"
fi

# 2. Audit S3 / datastore CLI tools
if command -v s5cmd >/dev/null 2>&1 || [ -x /usr/local/bin/s5cmd ] || [ -x /usr/bin/s5cmd ]; then
	mark_installed "InstallS5CMD.sh"
fi

# 3. Audit MariaDB vs. Oracle MySQL Server / Client
# (MariaDB symlinks /usr/sbin/mysqld and /usr/bin/mysql, so check mariadbd/mariadb first)
if [ -x /usr/sbin/mariadbd ] || command -v mariadbd >/dev/null 2>&1 || [ -x /usr/bin/mariadb ] || command -v mariadb >/dev/null 2>&1; then
	mark_installed "InstallMariaDB.sh"
elif [ -x /usr/sbin/mysqld ] || command -v mysqld >/dev/null 2>&1 || [ -x /usr/bin/mysql ] || command -v mysql >/dev/null 2>&1; then
	mark_installed "InstallMySQLServer.sh"
fi

# 4. Audit PostgreSQL Server / Client
if command -v postgres >/dev/null 2>&1 || [ -d /usr/lib/postgresql ] || command -v psql >/dev/null 2>&1; then
	mark_installed "InstallPostgreSQL.sh"
fi

exit 0

