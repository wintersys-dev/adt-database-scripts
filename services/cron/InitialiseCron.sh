#!/bin/sh
#: Name:        InitialiseCron.sh
#: Purpose:     Generates and installs the root crontab schedule for a database server node.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       InitialiseCron.sh
#:              InitialiseCron.sh [-h|--help]
#:              Parameters:
#:              None       Reads home directory from /home/homedir.dat and deployment settings via ExtractConfigValue.sh.
#:              Environment:
#:              HOME       Resolved automatically from /home/homedir.dat
#:              Dependencies:
#:              - /home/homedir.dat
#:              - ${HOME}/utilities/config/ExtractConfigValue.sh
#:              - ${HOME}/utilities/config/ExtractBuildStyleValues.sh
#:              - ${HOME}/utilities/config/CheckBuildStyle.sh
#:              - ${HOME}/utilities/processing/RunServiceCommand.sh
#:              - External binaries: cat, echo, grep, cut, awk, mktemp, rm, crontab, shuf, nice, sleep
#:              Exit Codes:
#:              0          Root crontab generated, installed, and cron service restarted cleanly
#:              1          Missing /home/homedir.dat, missing config helpers, or crontab installation failure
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

# Resolve the toolkit root directory from /home/homedir.dat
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
	"${ECHO}" "Error: Home configuration file missing at /home/homedir.dat" >&2
	exit 1
fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
extract_build_style_values_script="${HOME}/utilities/config/ExtractBuildStyleValues.sh"
check_build_style_script="${HOME}/utilities/config/CheckBuildStyle.sh"
audit_ssh_connections_script="${HOME}/utilities/security/AuditSSHConnections.sh"
setup_firewall_from_cron_script="${HOME}/services/cron/SetupFirewallFromCron.sh"
update_i_ps_script="${HOME}/utilities/processing/UpdateIPs.sh"
remove_expired_locks_script="${HOME}/utilities/housekeeping/RemoveExpiredLocks.sh"
monitor_for_overload_script="${HOME}/utilities/status/MonitorForOverload.sh"
is_database_up_script="${HOME}/utilities/status/IsDatabaseUp.sh"
check_network_manager_status_script="${HOME}/utilities/status/CheckNetworkManagerStatus.sh"
perform_emergency_restoration_from_cron_script="${HOME}/services/cron/PerformEmergencyRestorationFromCron.sh"
monitor_firewall_script="${HOME}/services/security/firewall/MonitorFirewall.sh"
enforce_permissions_script="${HOME}/utilities/security/EnforcePermissions.sh"
monitor_cron_script="${HOME}/utilities/status/MonitorCron.sh"
backup_from_cron_script="${HOME}/services/cron/BackupFromCron.sh"
update_software_script="${HOME}/utilities/software/UpdateSoftware.sh"
update_and_upgrade_script="${HOME}/installation/UpdateAndUpgrade.sh"
remove_expired_logs_script="${HOME}/utilities/housekeeping/RemoveExpiredLogs.sh"
load_monitoring_script="${HOME}/utilities/status/LoadMonitoring.sh"
archive_error_logs_script="${HOME}/utilities/housekeeping/ArchiveErrorLogs.sh"
cleanup_at_reboot_script="${HOME}/utilities/housekeeping/CleanupAtReboot.sh"
get_ip_script="${HOME}/utilities/processing/GetIP.sh"
activate_config_datastore_lightweight_script="${HOME}/services/datastore/config/ActivateConfigDatastoreLightweight.sh"
activate_config_datastore_heavyweight_script="${HOME}/services/datastore/config/ActivateConfigDatastoreHeavyweight.sh"
virus_scan_script="${HOME}/utilities/security/VirusScan.sh"
run_service_command_script="${HOME}/utilities/processing/RunServiceCommand.sh"

if [ -z "${HOME}" ] || [ ! -d "${HOME}" ]
then
	"${ECHO}" "Error: Resolved HOME directory '${HOME}' is invalid." >&2
	exit 1
fi

# Verify required configuration helpers exist
config_extractor="${extract_config_value_script}"
style_extractor="${extract_build_style_values_script}"
style_checker="${check_build_style_script}"

if [ ! -x "${config_extractor}" ] || [ ! -x "${style_extractor}" ] || [ ! -x "${style_checker}" ]
then
	"${ECHO}" "Error: One or more configuration helper scripts are missing or not executable under ${HOME}/utilities/config/" >&2
	exit 1
fi

# Stage the new crontab in a temporary file before installing via crontab(1)
tmp_cron="$(${MKTEMP})"
cleanup()
{
	"${RM}" -f "${tmp_cron}"
}
trap cleanup EXIT INT TERM HUP QUIT

# Resolve timezone settings from deployment configuration
SERVER_TIMEZONE_CONTINENT="$("${config_extractor}" 'SERVERTIMEZONECONTINENT')"
SERVER_TIMEZONE_CITY="$("${config_extractor}" 'SERVERTIMEZONECITY')"

if [ ! -d ${HOME}/runtime/logs/crontab ]
then
	"${MKDIR}" -p ${HOME}/runtime/logs/crontab
fi

logging=" >>${HOME}/runtime/logs/crontab/log.out 2>>${HOME}/runtime/logs/crontab/err.out "

# Write global cron environment headers
{
	"${ECHO}" "MAILTO=''"
	"${ECHO}" "HOME=${HOME}"
	if [ -n "${SERVER_TIMEZONE_CONTINENT}" ] && [ -n "${SERVER_TIMEZONE_CITY}" ]
	then
		"${ECHO}" "TZ=:${SERVER_TIMEZONE_CONTINENT}/${SERVER_TIMEZONE_CITY}"
	fi
	} > "${tmp_cron}"

	# Every minute tasks
	{
		"${ECHO}" "*/1 * * * * "${audit_ssh_connections_script}" ${logging}"
		"${ECHO}" "*/1 * * * * "${setup_firewall_from_cron_script}" ${logging}"
		"${ECHO}" "*/1 * * * * ${SLEEP} 30 && "${update_i_ps_script}" ${logging}"
		"${ECHO}" "*/1 * * * * "${remove_expired_locks_script}" ${logging}"
		"${ECHO}" "*/1 * * * * "${monitor_for_overload_script}" ${logging}"
		"${ECHO}" "*/1 * * * * "${is_database_up_script}" ${logging}"
		"${ECHO}" "*/1 * * * * "${check_network_manager_status_script}" ${logging}"
		"${ECHO}" "*/1 * * * * "${perform_emergency_restoration_from_cron_script}" ${logging}"
		} >> "${tmp_cron}"

		# Every 5 minutes tasks
		"${ECHO}" "*/5 * * * * ${SLEEP} 23 && "${monitor_firewall_script}" ${logging}" >> "${tmp_cron}"

		# Every 10 minutes tasks
		{
			"${ECHO}" "*/10 * * * * "${enforce_permissions_script}" ${logging}"
			"${ECHO}" "*/10 * * * * "${monitor_cron_script}" ${logging}"
			} >> "${tmp_cron}"

			# Scheduled database backup tasks
			{
				"${ECHO}" "2 * * * * "${backup_from_cron_script}" 'hourly' ${logging}"
				"${ECHO}" "30 2 * * * "${backup_from_cron_script}" 'daily' ${logging}"
				"${ECHO}" "30 3 * * 7 "${backup_from_cron_script}" 'weekly' ${logging}"
				"${ECHO}" "30 4 1 * * "${backup_from_cron_script}" 'monthly' ${logging}"
				"${ECHO}" "30 5 1 Jan,Mar,May,Jul,Sep,Nov * "${backup_from_cron_script}" 'bimonthly' ${logging}"
				} >> "${tmp_cron}"

				# Daily, hourly, and maintenance tasks
				{
					"${ECHO}" "22 4 * * * "${update_software_script}" ${logging}"
					"${ECHO}" "44 4 * * * "${update_and_upgrade_script}" ${logging}"
					"${ECHO}" "30 3 * * * "${remove_expired_logs_script}" ${logging}"
					"${ECHO}" "@hourly "${load_monitoring_script}" ${logging}"
					"${ECHO}" "@daily "${archive_error_logs_script}" ${logging}"
					} >> "${tmp_cron}"

					# Reboot initialization tasks
					{
						"${ECHO}" "@reboot "${cleanup_at_reboot_script}" ${logging}"
						"${ECHO}" "@reboot "${remove_expired_locks_script}" reboot ${logging}"
						"${ECHO}" "@reboot "${get_ip_script}" ${logging}"
						"${ECHO}" "@reboot "${load_monitoring_script}" 'reboot' ${logging}"
						"${ECHO}" "@reboot "${check_network_manager_status_script}" ${logging}"
						} >> "${tmp_cron}"

						datastore_style="$("${style_extractor}" "DATASTORECONFIGSTYLE" | ${AWK} -F':' '{print $NF}')"
						case "${datastore_style}" in
							lightweight)
								"${ECHO}" "@reboot "${activate_config_datastore_lightweight_script}" ${logging}" >> "${tmp_cron}"
								;;
							heavyweight)
								"${ECHO}" "@reboot "${activate_config_datastore_heavyweight_script}" ${logging}" >> "${tmp_cron}"
								;;
						esac

						# Optional scheduled virus scan based on build style
						if [ "$("${style_checker}" 'VIRUSSCANNER:')" = "1" ]
						then
							periodicity="$("${style_extractor}" 'VIRUSSCANNER' | "${AWK}" -F':' '{print $NF}')"
							case "${periodicity}" in
								daily|weekly|monthly)
									"${ECHO}" "@${periodicity} ${SLEEP} \$(${SHUF} -i1-1000 -n1) && ${NICE} -n 15 "${virus_scan_script}" ${logging}" >> "${tmp_cron}"
									;;
							esac
						fi

						# Install the staged crontab safely via crontab(1)
						if ! "${CRONTAB}" -u root "${tmp_cron}"
						then
							"${ECHO}" "Error: Failed to install root crontab from staging file." >&2
							exit 1
						fi

						# Restart the cron daemon to apply schedule changes cleanly
						service_runner="${run_service_command_script}"
						if [ -x "${service_runner}" ]
						then
							"${service_runner}" "cron" restart
						else
							"${ECHO}" "Error: Service runner missing or not executable at ${service_runner}" >&2
							exit 1
						fi

						exit 0
