#!/bin/sh
#: Name:        InstallCoreSoftware.sh
#: Purpose:     This will install all software on the database. If you add new software that
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InstallOptionalSoftware.sh [options]
#:              InstallOptionalSoftware.sh [-h|--help]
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

if [ ! -d ${HOME}/installation/logs ]
then
        "${MKDIR}" ${HOME}/installation/logs
fi

check_build_style_script="${HOME}/utilities/config/CheckBuildStyle.sh"
nala_wrapper="${HOME}/installation/nala_wrapper.sh"


if [ "$("${check_build_style_script}" '^FAIL2BAN:active')" = "1" ]
then
  ${HOME}/installation/InstallFail2Ban.sh
fi

#if [ "$("${check_build_style_script}" '^FIREWALL:iptables')" = "1" ]
#then
#  ${HOME}/installation/InstallIPTables.sh
#fi

if [ "$("${check_build_style_script}" 'EMAILUTIL:sendemail')" = "1" ]
then
        "${nala_wrapper}" install -y --no-install-recommends sendemail libnet-ssleay-perl libio-socket-ssl-perl
elif [ "$("${check_build_style_script}" 'EMAILUTIL:ssmtp')" = "1" ]
then
        "${nala_wrapper}" install -y --no-install-recommends ssmtp
elif [ "$("${check_build_style_script}" 'EMAILUTIL:msmtp')" = "1" ]
then
        "${nala_wrapper}" install -y --no-install-recommends msmtp msmtp-mta
elif [ "$("${check_build_style_script}" 'EMAILUTIL:mailutils')" = "1" ]
then
        "${nala_wrapper}" install -y --no-install-recommends mailutils
fi

${HOME}/installation/InstallDatabase.sh
