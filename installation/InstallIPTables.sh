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
set -

HOME="$(cat /home/homedir.dat)"
[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

${HOME}/installation/nala_wrapper.sh --machine-type database --cache-driver s3 remove ufw -y
${HOME}/installation/nala_wrapper.sh --machine-type database --cache-driver s3 install -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" iptables netfilter-persistent iptables-persistent -y
"${ECHO}" iptables-persistent iptables-persistent/autosave_v4 boolean true | "${SUDO}" debconf-set-selections
"${ECHO}" iptables-persistent iptables-persistent/autosave_v4 boolean true | "${SUDO}" debconf-set-selections
