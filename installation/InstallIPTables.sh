#!/bin/sh
#: Name:        InstallIPTables.sh
#: Purpose:     This script will install iptables
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallIPTables.sh [options]
#:              InstallIPTables.sh [-h|--help]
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

HOME="$(cat /home/homedir.dat)"
[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

# 1. Pre-seed debconf answers BEFORE installing iptables-persistent (v4 AND v6)
"${ECHO:-/bin/echo}" "iptables-persistent iptables-persistent/autosave_v4 boolean true" | "${DEBCONF_SET_SELECTIONS:-/usr/bin/debconf-set-selections}"
#"${ECHO:-/bin/echo}" "iptables-persistent iptables-persistent/autosave_v6 boolean true" | "${DEBCONF_SET_SELECTIONS:-/usr/bin/debconf-set-selections}"

# 2. Safely purge ufw only if currently installed
if "${DPKG:-/usr/bin/dpkg}" -s ufw >/dev/null 2>&1
then
	DEBIAN_FRONTEND=noninteractive "${APT_GET:-/usr/bin/apt-get}" purge -y ufw </dev/null
fi

"${ECHO:-/bin/echo}" "iptables-persistent iptables-persistent/autosave_v4 boolean true" | "${DEBCONF_SET_SELECTIONS:-/usr/bin/debconf-set-selections}"
"${ECHO:-/bin/echo}" "iptables-persistent iptables-persistent/autosave_v6 boolean true" | "${DEBCONF_SET_SELECTIONS:-/usr/bin/debconf-set-selections}"
DEBIAN_FRONTEND=noninteractive "${NALA:-/usr/bin/nala}" install -y iptables netfilter-persistent iptables-persistent </dev/null


# 3. Install iptables-persistent 
# Note can't use nala_wrapper.sh here
#"${NALA}" install iptables netfilter-persistent iptables-persistent -y

