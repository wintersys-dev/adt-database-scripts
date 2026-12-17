#!/bin/sh
#: Name:        SetupFirewall.sh
#: Purpose:     Enforces Fail2Ban jails, TCP wrappers, SSH AllowUsers whitelists, and active firewall rulesets.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       SetupFirewall.sh
#:              SetupFirewall.sh [-h|--help]
#:              Parameters:
#:              None       Reads BUILDMACHINEIP, SERVERUSER, SSHPORT, VPCIPRANGE, FIREWALL, FAIL2BAN, and ACTIVEFIREWALLS.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat and exported
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/utilities/config/ExtractBuildStyleValues.sh
#:              - ${HOME}/utilities/config/CheckConfigValue.sh
#:              - ${HOME}/utilities/processing/RunServiceCommand.sh
#:              - ${HOME}/services/security/config/fail2ban.conf
#:              - ${HOME}/services/security/firewall/<firewall>/*
#:              - External binaries: cat, echo, printf, grep, cut, awk, sed, mkdir, cp, rm, find, touch, sshd
#:              Exit Codes:
#:              0          Firewall, Fail2Ban, and SSH hardening rules applied cleanly
#:              1          Missing /home/homedir.dat, missing firewall backend, or configuration failure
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
check_config_value_script="${HOME}/utilities/config/CheckConfigValue.sh"
run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

config_extractor="${extract_config_value_script}"
style_extractor="${extract_build_style_values_script}"
config_checker="${check_config_value_script}"
service_runner="${run_service_command_script}"

set +e
BUILD_MACHINE_IP="$("${config_extractor}" 'BUILDMACHINEIP')"
SERVER_USER="$("${config_extractor}" 'SERVERUSER')"
SSH_PORT="$("${config_extractor}" 'SSHPORT')"
VPC_IP_RANGE="$("${config_extractor}" 'VPCIPRANGE')"

firewall="$("${style_extractor}" "FIREWALL" | ${AWK} -F':' '{print $2}')"
fail2ban_state="$("${style_extractor}" "FAIL2BAN" | ${AWK} -F':' '{print $NF}')"
firewall_dir="${HOME}/services/security/firewall/${firewall}"
reload_firewall_script="${firewall_dir}/ReloadFirewall.sh"
set -e

# 1. Fail2Ban Jail Enforcement
if [ "${fail2ban_state}" = "active" ]
then
	if [ ! -d /etc/fail2ban/jail.d ]
	then
		"${MKDIR}" -p /etc/fail2ban/jail.d
	fi

	if [ ! -f /etc/fail2ban/jail.d/jail.local ] || ! "${GREP}" -q '#ADTFAIL2BAN' /etc/fail2ban/jail.d/jail.local
	then
		fail2ban_tmpl="${HOME}/services/security/config/fail2ban.conf"
		if [ ! -r "${fail2ban_tmpl}" ]
		then
			"${ECHO}" "Error: Fail2Ban template missing at ${fail2ban_tmpl}" >&2
			exit 1
		fi

		"${CP}" "${fail2ban_tmpl}" /etc/fail2ban/jail.d/jail.local
		[ -n "${SSH_PORT}" ] && "${SED}" -i "s|XXXXSSHPORTXXXX|${SSH_PORT}|g" /etc/fail2ban/jail.d/jail.local
		[ -n "${VPC_IP_RANGE}" ] && "${SED}" -i "s|#XXXXVPCIPRANGEXXXX|${VPC_IP_RANGE}|g" /etc/fail2ban/jail.d/jail.local
		[ -n "${BUILD_MACHINE_IP}" ] && "${SED}" -i "s|#XXXXBUILDMACHINEIPXXXX|${BUILD_MACHINE_IP}/32|g" /etc/fail2ban/jail.d/jail.local
		"${service_runner}" fail2ban restart
	fi
fi

# Clear active marker if firewall.dat was touched within the last minute
if [ -f "${HOME}/runtime/firewall.dat" ] && [ -n "$(${FIND} "${HOME}/runtime/firewall.dat" -mmin -1 -print 2>/dev/null)" ]
then
	"${RM}" -f "${HOME}/runtime/FIREWALL-ACTIVE"
fi

if [ -f "${HOME}/runtime/FIREWALL-ACTIVE" ]
then
	exit 0
fi

# 2. Idempotent TCP Wrappers (/etc/hosts.allow & /etc/hosts.deny)
if [ -n "${VPC_IP_RANGE}" ]
then
	vpc_prefix="$("${PRINTF}" '%s\n' "${VPC_IP_RANGE}" | "${AWK}" -F'.' '{print $1 "." $2 "." $3 "."}')"
	allow_vpc="sshd : ${vpc_prefix}"
	if [ ! -f /etc/hosts.allow ] || ! "${GREP}" -Fqx "${allow_vpc}" /etc/hosts.allow
	then
		"${ECHO}" "${allow_vpc}" >> /etc/hosts.allow
	fi
fi

if [ -n "${BUILD_MACHINE_IP}" ]
then
	allow_build="sshd : ${BUILD_MACHINE_IP}"
	if [ ! -f /etc/hosts.allow ] || ! "${GREP}" -Fqx "${allow_build}" /etc/hosts.allow
	then
		"${ECHO}" "${allow_build}" >> /etc/hosts.allow
	fi
fi

if [ ! -f /etc/hosts.deny ] || ! "${GREP}" -Fqx "ALL : ALL" /etc/hosts.deny
then
	"${ECHO}" "ALL : ALL" >> /etc/hosts.deny
fi

if [ "$("${config_checker}" 'ACTIVEFIREWALLS:1')" = "0" ] && [ "$("${config_checker}" 'ACTIVEFIREWALLS:3')" = "0" ]
then
	exit 0
fi

if [ -f "${HOME}/runtime/authenticator/ipaddresses.dat" ]
then
	"${RM}" -f "${HOME}/runtime/authenticator/ipaddresses.dat"
fi

# 3. Idempotent SSH AllowUsers Hardening
sshd_dropin_dir="/etc/ssh/sshd_config.d"
sshd_hardening_conf="${sshd_dropin_dir}/99-hardening.conf"
if [ ! -d "${sshd_dropin_dir}" ]
then
	"${MKDIR}" -p "${sshd_dropin_dir}"
fi
if [ ! -f "${sshd_hardening_conf}" ]
then
	"${TOUCH}" "${sshd_hardening_conf}"
fi

updated_ssh="0"
if [ -n "${SERVER_USER}" ] && [ -n "${VPC_IP_RANGE}" ]
then
	allow_vpc_ssh="AllowUsers ${SERVER_USER}@${VPC_IP_RANGE}"
	if ! "${GREP}" -Fq "${VPC_IP_RANGE}" /etc/ssh/sshd_config && ! "${GREP}" -Fqx "${allow_vpc_ssh}" "${sshd_hardening_conf}"
	then
		"${ECHO}" "${allow_vpc_ssh}" >> "${sshd_hardening_conf}"
		updated_ssh="1"
	fi
fi

if [ -n "${SERVER_USER}" ] && [ -n "${BUILD_MACHINE_IP}" ]
then
	allow_build_ssh="AllowUsers ${SERVER_USER}@${BUILD_MACHINE_IP}"
	if ! "${GREP}" -Fq "${BUILD_MACHINE_IP}" /etc/ssh/sshd_config && ! "${GREP}" -Fqx "${allow_build_ssh}" "${sshd_hardening_conf}"
	then
		"${ECHO}" "${allow_build_ssh}" >> "${sshd_hardening_conf}"
		updated_ssh="1"
	fi
fi

if [ "${updated_ssh}" = "1" ]
then
	if [ -x /usr/sbin/sshd ] && ! "${SSHD}" -t
	then
		"${ECHO}" "Error: sshd configuration test failed after updating ${sshd_hardening_conf}; skipping SSH restart to prevent lockout." >&2
		exit 1
	fi
	"${service_runner}" "ssh" restart
fi

# 4. Firewall Backend Rule Enforcement
if [ -z "${firewall}" ] || [ ! -d "${HOME}/services/security/firewall/${firewall}" ]
then
	"${ECHO}" "Error: Firewall driver directory missing or invalid for '${firewall}'." >&2
	exit 1
fi

if [ "${firewall}" = "ufw" ]
then
	${HOME}/installation/InstallUFW.sh
elif [ "${firewall}" = "iptables" ]
then
	${HOME}/installation/InstallIPTables.sh
fi

updated="0"
failed="0"

for fw_step in \
InitialiseFirewall.sh \
KnickersUp.sh \
DenyAuthenticator.sh \
AllowCustomPorts.sh \
AllowBuildMachine.sh \
AllowVPC.sh
do
	step_script="${firewall_dir}/${fw_step}"
	if [ ! -x "${step_script}" ]
	then
		"${ECHO}" "Error: Firewall step script missing or not executable at ${step_script}" >&2
		exit 1
	fi

	set +e
	"${step_script}"
	step_exit="$?"
	set -e

	if [ "${step_exit}" -eq 10 ]
	then
		updated="1"
	elif [ "${step_exit}" -ne 0 ]
	then
		"${ECHO}" "Error: ${fw_step} failed with exit code ${step_exit}." >&2
		#if one step fails we don't want to exit yet we want to try the next step so we just log the error and set a 'failed' flag
		failed="1"
	fi
done

"${reload_firewall_script}" "${updated}"

if [ "${failed}" -eq 1 ]
then
	"${ECHO}" "Error: Seting up firewall failed at least one step." >&2
	exit 1
else
	exit 0
fi
