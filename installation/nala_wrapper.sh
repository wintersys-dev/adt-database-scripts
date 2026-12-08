#!/bin/sh
#: Name:        nala_wrapper.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (nala_wrapper.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       nala_wrapper.sh [options]
#:              nala_wrapper.sh [-h|--help]
###################################################################################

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

set -x

# Wait for another package manager process to finish.
while "${FUSER:-/usr/bin/fuser}" /var/lib/dpkg/lock-frontend >/dev/null 2>&1
do
    "${ECHO:-echo}" "Waiting for another package manager process to complete..."
    "${SLEEP:-sleep}" 5
done

# Retry configuration.
MAX_RETRIES=5
RETRY_COUNT=0
COMMAND_STATUS=0

# Execute the Nala command with the supplied arguments.
while [ "${RETRY_COUNT}" -lt "${MAX_RETRIES}" ]
do
    RETRY_COUNT=$((RETRY_COUNT + 1))

    if "${NALA:-/usr/bin/nala}" "$@"
    then
        "${ECHO:-echo}" "SUCCESS: Nala command completed successfully."
        exit 0
    else
        COMMAND_STATUS=$?

        "${ECHO:-echo}" "WARNING: Nala command failed (attempt ${RETRY_COUNT}/${MAX_RETRIES}, exit code: ${COMMAND_STATUS})."

        if [ "${RETRY_COUNT}" -lt "${MAX_RETRIES}" ]
        then
            "${ECHO:-echo}" "Retrying in 5 seconds..."
            "${SLEEP:-sleep}" 5
        fi
    fi
done

"${ECHO:-echo}" "ERROR: Nala command failed after ${MAX_RETRIES} attempts."

exit "${COMMAND_STATUS}"
