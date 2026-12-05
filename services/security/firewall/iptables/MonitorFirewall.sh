#!/bin/sh
#: Name:        MonitorFirewall.sh
#: Purpose:     Audits live netfilter-persistent and iptables INPUT DROP policy state and sends email alerts on failure.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       MonitorFirewall.sh
#:              MonitorFirewall.sh [-h|--help]
#:              Parameters:
#:              None       Checks ACTIVEFIREWALLS, host uptime (>= 600s), INSTALLED_SUCCESSFULLY, netfilter-persistent, and iptables.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/CheckConfigValue.sh
#:              - ${HOME}/services/datastore/config/wrapper/ListFromDatastore.sh
#:              - ${HOME}/utilities/processing/RunServiceCommand.sh
#:              - ${HOME}/utilities/processing/GetPublicIP.sh
#:              - ${HOME}/services/email/SendEmail.sh
#:              - /usr/sbin/iptables
#:              - External binaries: cat, echo, printf, grep, cut, awk, rm
#:              Exit Codes:
#:              0          Firewall status audited cleanly (healthy, bypassed, or alert dispatched)
#:              1          Missing /home/homedir.dat or missing required netfilter binaries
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
####################################################################################
set -e

# Resolve the server toolkit root directory from /home/homedir.dat
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

	export HOME
else
	"${ECHO}" "Application framework configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
list_from_datastore_script="${HOME}/services/datastore/config/wrapper/ListFromDatastore.sh"
run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"
get_public_ip_script="${HOME}/utilities/processing/GetPublicIP.sh"
send_email_script="${HOME}/services/email/SendEmail.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

config_checker="${check_config_value_script}"
if [ "$("${config_checker}" 'ACTIVEFIREWALLS:1')" = "0" ] && [ "$("${config_checker}" 'ACTIVEFIREWALLS:3')" = "0" ]
then
	exit 0
fi

uptime_secs="$(${AWK} -F'.' '{print $1}' /proc/uptime)"
if [ "${uptime_secs:-0}" -lt 600 ]
then
	exit 0
fi

set +e
installed_flag="$("${list_from_datastore_script}" "config" "INSTALLED_SUCCESSFULLY" 2>/dev/null)"
set -e

if [ -z "${installed_flag}" ]
then
	exit 0
fi

if [ ! -x /usr/sbin/iptables ]
then
	"${ECHO}" "Error: ${IPTABLES} not found or not executable." >&2
	exit 1
fi

set +e
service_status="$("${run_service_command_script}" netfilter-persistent status 2>/dev/null)"
iptables_rules="$(${IPTABLES} --list-rules 2>/dev/null)"
set -e

firewall_healthy="1"

if ! printf '%s\n' "${service_status}" | "${GREP}" -q 'Loaded:.*enabled' || \
! printf '%s\n' "${service_status}" | "${GREP}" -q 'Active: active' || \
! printf '%s\n' "${iptables_rules}" | "${GREP}" -Eq '^-P INPUT DROP'
then
	firewall_healthy="0"
fi

if [ "${firewall_healthy}" = "0" ]
then
	set +e
	public_ip="$("${get_public_ip_script}" 2>/dev/null)"
	"${send_email_script}" \
	"FIREWALL (iptables) INACTIVE" \
	"Just so you know, your firewall is inactive on machine ${public_ip:-unknown}. The machine may still be initialising after a reboot, which can take some minutes, but if these messages continue indefinitely, then you need to look into why the firewall is inactive." \
	"ERROR"
	set -e

	if [ -f "${HOME}/runtime/FIREWALL-ACTIVE" ]
	then
		"${RM}" -f "${HOME}/runtime/FIREWALL-ACTIVE"
	fi
fi

exit 0
