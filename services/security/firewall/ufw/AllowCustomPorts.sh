#!/bin/sh
#: Name:        AllowCustomPorts.sh
#: Purpose:     Synchronizes custom UFW allow/limit rules and Cloudflare edge CIDR entries from firewall.dat.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       AllowCustomPorts.sh
#:              AllowCustomPorts.sh [-h|--help]
#:              Parameters:
#:              None       Reads NOREVERSEPROXIES, FIREWALL mode, and ${HOME}/runtime/firewall.dat.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/utilities/config/ExtractBuildStyleValues.sh
#:              - ${HOME}/runtime/firewall.dat
#:              - /usr/sbin/ufw
#:              - /usr/bin/curl
#:              - External binaries: cat, echo, printf, grep, cut, awk, sed, hostname
#:              Exit Codes:
#:              0          Custom UFW port rules verified; no structural changes applied
#:              1          Missing /home/homedir.dat, missing required tools, or UFW execution failure
#:              10         Active UFW ruleset updated with custom port changes (signals ReloadFirewall.sh)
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

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

if [ ! -x /usr/sbin/ufw ]
then
	"${ECHO}" "Error: ${UFW} not found or not executable." >&2
	exit 1
fi

config_extractor="${extract_config_value_script}"
style_extractor="${extract_build_style_values_script}"

set +e
NO_REVERSE_PROXIES="$("${config_extractor}" 'NOREVERSEPROXIES')"
fw_mode="$("${style_extractor}" "FIREWALL" | ${AWK} -F':' '{print $3}')"
set -e

if [ "${fw_mode}" = "limit" ]
then
	openness="limit"
else
	openness="allow"
fi

host_name="$(${HOSTNAME})"
case "${host_name}" in
	ws-*)
		if [ "${NO_REVERSE_PROXIES}" != "0" ]
		then
			openness="allow"
		fi
		;;
esac

# Check whether a UFW rule for (port, ip_address) already exists in $(ufw status)
ufw_rule_exists()
{
	check_port="${1}"
	check_ip="${2}"
	status_snapshot="${3}"

	if [ "${check_ip}" = "0.0.0.0/0" ]
	then
		src_pattern="Anywhere"
	else
		src_pattern="${check_ip}"
	fi

	"${PRINTF}" '%s\n' "${status_snapshot}" | "${GREP}" -Eq "^${check_port}(/tcp)?[[:space:]]+(ALLOW|LIMIT)[[:space:]]+${src_pattern}([[:space:]]|$)"
}

updated="0"
firewall_dat="${HOME}/runtime/firewall.dat"

if [ -f "${firewall_dat}" ]
then
	ports=""
	case "${host_name}" in
		*-rp-*)
			ports="$(${GREP} "^REVERSEPROXYPORTS:" "${firewall_dat}" 2>/dev/null | ${SED} 's/^REVERSEPROXYPORTS://g' || true)"
			;;
		ws-*)
			ports="$(${GREP} "^WEBSERVERPORTS:" "${firewall_dat}" 2>/dev/null | ${SED} 's/^WEBSERVERPORTS://g' || true)"
			;;
		*-auth-*)
			ports="$(${GREP} "^AUTHENTICATORPORTS:" "${firewall_dat}" 2>/dev/null | ${SED} 's/^AUTHENTICATORPORTS://g' || true)"
			;;
	esac

	set +e
	ufw_status="$(${UFW} status 2>/dev/null)"
	set -e

	for port_token in ${ports}
	do
		delete="no"
		port=""
		ip_address=""

		case "${port_token}" in
			*ipv4*)
				port="$("${PRINTF}" '%s\n' "${port_token}" | "${AWK}" -F'|' '{print $1}')"
				ip_address="$("${PRINTF}" '%s\n' "${port_token}" | "${AWK}" -F'|' '{print $4}')"
				if [ "$("${PRINTF}" '%s\n' "${port_token}" | "${AWK}" -F'|' '{print $6}')" = "DELETE" ]
				then
					delete="yes"
				fi
				;;
			*)
				continue
				;;
		esac

		if [ -z "${port}" ] || [ -z "${ip_address}" ]
		then
			continue
		fi

		if [ "${ip_address}" = "cloudflare" ]
		then
			cf_ips="$(${CURL} -fsSL --connect-timeout 10 --max-time 30 "https://cloudflare.com" 2>/dev/null || true)"
			for ip in ${cf_ips}
			do
				"${PRINTF}" '%s\n' "${ip}" | "${GREP}" -Eq '^[0-9.]+/[0-9]+$' || continue

				if [ "${delete}" = "yes" ]
				then
					if ufw_rule_exists "${port}" "${ip}" "${ufw_status}"
					then
						"${UFW}" delete allow from "${ip}" to any port "${port}" >/dev/null 2>&1 || true
						"${UFW}" delete limit from "${ip}" to any port "${port}" >/dev/null 2>&1 || true
						updated="1"
					fi
				elif ! ufw_rule_exists "${port}" "${ip}" "${ufw_status}"
				then
					"${UFW}" "${openness}" from "${ip}" to any port "${port}" >/dev/null
					updated="1"
				fi
			done
			set +e
			ufw_status="$(${UFW} status 2>/dev/null)"
			set -e
		elif [ "${delete}" != "yes" ]
		then
			if ! ufw_rule_exists "${port}" "${ip_address}" "${ufw_status}"
			then
				"${UFW}" "${openness}" from "${ip_address}" to any port "${port}" >/dev/null
				updated="1"
				set +e
				ufw_status="$(${UFW} status 2>/dev/null)"
				set -e
			fi
		else
			if ufw_rule_exists "${port}" "${ip_address}" "${ufw_status}"
			then
				"${UFW}" delete allow from "${ip_address}" to any port "${port}" >/dev/null 2>&1 || true
				"${UFW}" delete limit from "${ip_address}" to any port "${port}" >/dev/null 2>&1 || true
				updated="1"
				set +e
				ufw_status="$(${UFW} status 2>/dev/null)"
				set -e
			fi
		fi
	done
fi

if [ "${updated}" = "1" ]
then
	exit 10
else
	exit 0
fi
