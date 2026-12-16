#!/bin/sh
#: Name:        ResolveBucketName.sh
#: Purpose:     Resolves target S3 bucket naming topologies from a bucket classification type and optional specifier.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       ResolveBucketName.sh <bucket_type> [additional_specifier]
#:              ResolveBucketName.sh [-h|--help]
#:              Parameters:
#:              $1         [Required] Target bucket classification type (e.g., ssl, config, asset, backup-web, backup-db, ad-hoc, all)
#:              $2         [Optional] Contextual tracking suffix or explicit bucket name for "ad-hoc" mode
#:              Environment:
#:              HOME       Root directory of the server deployment toolkit (falls back to /home/homedir.dat if unset)
#:              Dependencies:
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - External binaries: cat, echo, grep, cut, sed, fold, head, tr
#:              Exit Codes:
#:              0          Target bucket name resolved and printed to stdout
#:              1          Missing configuration, invalid arguments, or unsupported bucket type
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

# Resolve HOME from environment or fallback /home/homedir.dat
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

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: HOME environment variable is unset or invalid." >&2
	exit 1
fi

# Validate mandatory positional parameters
if [ -z "${1}" ]
then
	"${ECHO}" "Error: ResolveBucketName.sh requires at least 1 argument (<bucket_type>)." >&2
	exit 1
fi

bucket_type="${1}"
additional_specifier="${2}"

# Verify config extractor helper exists
config_extractor="${extract_config_value_script}"
if [ ! -x "${config_extractor}" ]
then
	"${ECHO}" "Error: Configuration extractor script missing or not executable at ${config_extractor}" >&2
	exit 1
fi

HOSTNAME_VAL="$(${HOSTNAME})"

# Retrieve core deployment context variables from node configuration
if "${ECHO}" "${HOSTNAME_VAL}" | "${GREP}" -q '\-auth-'
then
	WEBSITE_URL="$("${config_extractor}" 'AUTHSERVERURL')"
	DNS_CHOICE="$("${config_extractor}" 'AUTHDNSCHOICE')"
else
	WEBSITE_URL="$("${config_extractor}" 'WEBSITEURL')"
	DNS_CHOICE="$("${config_extractor}" 'DNSCHOICE')"
fi

if [ -z "${WEBSITE_URL}" ] && [ "${bucket_type}" != "auth" ] && [ "${bucket_type}" != "auth-ssl" ] && [ "${bucket_type}" != "auth-config" ] && [ "${bucket_type}" != "ad-hoc" ] && [ "${bucket_type}" != "all" ]
then
	"${ECHO}" "Error: Failed to fetch required configuration variable WEBSITEURL." >&2
	exit 1
fi

SSL_GENERATION_SERVICE="$("${config_extractor}" 'SSLGENERATIONSERVICE')"

# Resolve config suffix: prefer explicit specifier if supplied, otherwise derive from SERVERUSER
config_suffix="${additional_specifier}"
if [ -z "${config_suffix}" ]
then
	SERVER_USER="$("${config_extractor}" 'SERVERUSER')"
	config_suffix="$(${ECHO} "${SERVER_USER}" | ${FOLD} -w 4 | ${HEAD} -n 1 | ${TR} '[:upper:]' '[:lower:]')"
fi

# Construct the target bucket name based on bucket classification
case "${bucket_type}" in
	"ssl")
		if [ "${SSL_GENERATION_SERVICE}" = "LETSENCRYPT" ]
		then
			service_token="lets"
		elif [ "${SSL_GENERATION_SERVICE}" = "ZEROSSL" ]
		then
			service_token="zero"
		else
			"${ECHO}" "Error: Unsupported or empty SSLGENERATIONSERVICE '${SSL_GENERATION_SERVICE}'." >&2
			exit 1
		fi
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-${DNS_CHOICE}-${service_token}-ssl"
		;;
	"auth-ssl")
		AUTH_SERVER_URL="$("${config_extractor}" 'AUTHSERVERURL')"
		AUTH_DNS_CHOICE="$("${config_extractor}" 'AUTHDNSCHOICE')"
		if [ "${SSL_GENERATION_SERVICE}" = "LETSENCRYPT" ]
		then
			service_token="lets"
		elif [ "${SSL_GENERATION_SERVICE}" = "ZEROSSL" ]
		then
			service_token="zero"
		else
			"${ECHO}" "Error: Unsupported or empty SSLGENERATIONSERVICE '${SSL_GENERATION_SERVICE}'." >&2
			exit 1
		fi
		active_bucket="adt-$(${ECHO} "${AUTH_SERVER_URL}" | ${SED} 's/\./-/g')-${AUTH_DNS_CHOICE}-${service_token}-ssl"
		;;
	"multi-region")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-multi-region"
		;;
	"software-cache")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-software-cache"
		;;
	"webroot-sync")
		active_bucket="adt-$(${ECHO} ${WEBSITE_URL} | ${SED} 's/\./-/g')-webroot-sync-tunnel$("${ECHO}" ${additional_specifier} | "${SED}" 's:/:-:g')"
		;;
	"config")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}-config" | ${SED} 's/\./-/g')-${config_suffix}"
		;;
	"auth-config")
		AUTH_SERVER_URL="$("${config_extractor}" 'AUTHSERVERURL')"
		active_bucket="adt-$(${ECHO} "${AUTH_SERVER_URL}-config" | ${SED} 's/\./-/g')-${config_suffix}"
		;;
	"asset")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}-assets-${additional_specifier}" | ${SED} -e 's/\./-/g' -e 's;/;-;g' -e 's/--/-/g')"
		;;
	"scaling"|"backup-webroot")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-${additional_specifier}"
		;;
	"firewall-auth-laptop-ips"|"whitelist-auth-laptop-ips"|"firewall-emailed-links"|"whitelist-emailed-links"|"basic-auth-credentials")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-${bucket_type}"
		;;
	"wire-guard")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-wireguard"
		;;
	"wire-guard-emails")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-wireguard-emails"
		;;
	"wire-guard-emailed-links")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-wireguard-emailed-links"
		;;
	"backup-db")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-db-${additional_specifier}"
		;;
	"dbaas")
		active_bucket="adt-$(${ECHO} "${WEBSITE_URL}" | ${SED} 's/\./-/g')-${DNS_CHOICE}-dbaas"
		;;
	"ad-hoc")
		active_bucket="${additional_specifier}"
		;;
	"all")
		active_bucket="all"
		;;
	*)
		"${ECHO}" "Error: Unknown bucket classification type '${bucket_type}'." >&2
		exit 1
		;;
esac

if [ -z "${active_bucket}" ]
then
	"${ECHO}" "Error: Resolved target bucket name is empty for classification '${bucket_type}'." >&2
	exit 1
fi

"${ECHO}" "${active_bucket}"
exit 0
