#!/bin/sh
#: Name:        KnickersUp.sh
#: Purpose:     Enforces default-deny IPv4/IPv6 firewall posture, loopback rules, and ICMP echo drop (KnickersUp).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       KnickersUp.sh
#:              KnickersUp.sh [-h|--help]
#:              Parameters:
#:              None       Applies baseline lockdown posture once and records ${HOME}/runtime/KNICKERS_ARE_UP.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - /usr/sbin/iptables
#:              - /usr/sbin/ip6tables
#:              - External binaries: cat, echo, grep, cut, mkdir, touch
#:              Exit Codes:
#:              0          Lockdown posture already active; no changes made
#:              1          Missing /home/homedir.dat, missing netfilter binaries, or rule enforcement failure
#:              10         Active iptables/ip6tables chains updated with lockdown posture (signals ReloadFirewall.sh)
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

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

if [ ! -x /usr/sbin/iptables ] || [ ! -x /usr/sbin/ip6tables ]
then
	"${ECHO}" "Error: ${IPTABLES} or ${IP6TABLES} not found or not executable." >&2
	exit 1
fi

ensure_v4_insert()
{
	if ! "${IPTABLES}" -C "$@" >/dev/null 2>&1
	then
		"${IPTABLES}" -I "$@"
	fi
}

ensure_v4_append()
{
	if ! "${IPTABLES}" -C "$@" >/dev/null 2>&1
	then
		"${IPTABLES}" -A "$@"
	fi
}

ensure_v6_append()
{
	if ! "${IP6TABLES}" -C "$@" >/dev/null 2>&1
	then
		"${IP6TABLES}" -A "$@"
	fi
}

updated="0"
runtime_dir="${HOME}/runtime"
lockdown_flag="${runtime_dir}/KNICKERS_ARE_UP"

if [ ! -f "${lockdown_flag}" ]
then
	ensure_v4_insert INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
	ensure_v4_append INPUT -p icmp -m icmp --icmp-type 8 -j DROP
	ensure_v4_append INPUT -i lo -j ACCEPT
	ensure_v4_append OUTPUT -o lo -j ACCEPT

	"${IPTABLES}" -P INPUT DROP
	"${IPTABLES}" -P FORWARD DROP
	"${IPTABLES}" -P OUTPUT ACCEPT

	ensure_v6_append INPUT -i lo -j ACCEPT
	ensure_v6_append OUTPUT -o lo -j ACCEPT

	"${IP6TABLES}" -P INPUT DROP
	"${IP6TABLES}" -P FORWARD DROP
	"${IP6TABLES}" -P OUTPUT DROP

	if [ ! -d "${runtime_dir}" ]
	then
		"${MKDIR}" -p "${runtime_dir}"
	fi

	"${TOUCH}" "${lockdown_flag}"
	updated="1"
fi

if [ "${updated}" = "1" ]
then
	exit 10
else
	exit 0
fi
