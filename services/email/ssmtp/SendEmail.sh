#!/bin/sh
#: Name:        SendEmail.sh
#: Purpose:     Sends emails via ssmtp and mail utilities using configured SMTP provider settings.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       SendEmail.sh <subject> <message> <to_address> [content_type]
#:              SendEmail.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] The subject line of the email.
#:              $2         [Required] The body text of the email.
#:              $3         [Required] The recipient email address or "system" for the configured system recipient.
#:              $4         [Optional] The email content type (e.g. "HTML", "default").
#:              Environment:
#:              HOME       Root directory of the ADT webserver scripts (e.g. /root)
#:              Dependencies:
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - /etc/ssmtp/ssmtp.conf
#:              - External binaries: echo, grep, cut, cat, sed, touch, mail
#:              Exit Codes:
#:              0          Email dispatched cleanly via ssmtp/mail
#:              1          Missing arguments, layout faults, invalid provider config, or send failure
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

# Resolve the toolkit root directory from the server tracking file
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

else
	echo "Application root configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"

# Verify HOME is set and points to the ADT webserver directory
if [ -z "${HOME}" ]
then
	"${ECHO}" "Webserver toolkit root directory not found at ${HOME}" >&2
	exit 1
fi

# Validate minimum required positional arguments
if [ -z "${1}" ] || [ -z "${2}" ] || [ -z "${3}" ]
then
	"${ECHO}" "Error: Minimum of 3 arguments required with 1 optional argument." >&2
	"${ECHO}" "Usage: $0 <subject> <message> <to_address> [content_type]" >&2
	exit 1
fi

subject="${1}"
message="${2}"
to_address="${3}"
content_type="${4}"

# Extract SMTP and sender configuration values
email_provider="$("${extract_config_value_script}" 'EMAILPROVIDER')"
from_address="$("${extract_config_value_script}" 'SYSTEMFROMEMAILADDRESS')"
from_name="$("${extract_config_value_script}" 'WEBSITEDISPLAYNAME' | "${SED}" 's/_/ /g')"
username="$("${extract_config_value_script}" 'EMAILUSERNAME')"
password="$("${extract_config_value_script}" 'EMAILPASSWORD')"

# Resolve recipient address ("system" maps to configured SYSTEMTOEMAILADDRESS)
if [ "${to_address}" = "system" ]
then
	target_address="$("${extract_config_value_script}" 'SYSTEMTOEMAILADDRESS')"
else
	target_address="${to_address}"
fi

if [ -z "${target_address}" ]
then
	"${ECHO}" "Error: Target recipient email address could not be resolved." >&2
	exit 1
fi

if [ "${content_type}" = "default" ]
then
	content_type=""
fi

# Perform one-time initialization of /etc/ssmtp/ssmtp.conf if not yet configured
if [ ! -f "${HOME}/runtime/SSMTP_INITIALISED" ]
then
	case "${email_provider}" in
		1)
			mailhub="smtp-pulse.com:2525"
			;;
		2)
			mailhub="in-v3.mailjet.com:587"
			;;
		3)
			mailhub="email-smtp.eu-west-1.amazonaws.com:587"
			;;
		4)
			mailhub="mail.smtp2go.com:587"
			;;
		5)
			mailhub="smtp.sendgrid.net:587"
			;;
		6)
			mailhub="smtp.elasticemail.com:587"
			;;
		*)
			"${ECHO}" "Error: Unsupported or unconfigured EMAILPROVIDER value '${email_provider}'." >&2
			exit 1
			;;
	esac

	if [ ! -d /etc/ssmtp ]
	then
		"${ECHO}" "Error: ssmtp configuration directory missing at /etc/ssmtp" >&2
		exit 1
	fi

	{
		"${ECHO}" "mailhub=${mailhub}"
		"${ECHO}" "AuthUser=${username}"
		"${ECHO}" "AuthPass=${password}"
		"${ECHO}" "UseTLS=YES"
		"${ECHO}" "FromLineOverride=YES"
		"${ECHO}" "UseSTARTTLS=YES"
		} > /etc/ssmtp/ssmtp.conf

		"${TOUCH}" "${HOME}/runtime/SSMTP_INITIALISED"
	fi

	# Dispatch email via mail utility and capture exit status explicitly
	set +e
	if [ "${content_type}" = "HTML" ]
	then
		"${ECHO}" "${message}" | "${MAIL}" -s "${subject}" -a "From: ${from_name} <${from_address}>" "${target_address}" -a 'Content-Type: text/html'
		exit_code="$?"
	else
		"${ECHO}" "${message}" | "${MAIL}" -s "${subject}" -a "From: ${from_name} <${from_address}>" "${target_address}"
		exit_code="$?"
	fi
	set -e

	if [ "${exit_code}" -ne 0 ]
	then
		"${ECHO}" "Error: Failed to send email via ssmtp/mail (exit code ${exit_code})." >&2
		exit 1
	fi

	exit 0
