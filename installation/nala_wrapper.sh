#!/bin/sh
#: Name:        nala_wrapper.sh
#: Purpose:     Wintersys Agile Deployment Toolkit wrapper for Nala with S3 cross-tier .deb read-through caching and atomic process locking.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.1
#:
#: Usage:       nala_wrapper.sh [--refresh-cache] [--cache-ttl <days>] <nala-args...>
#:              nala_wrapper.sh [-h|--help]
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

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
        grep '^#:' "$0" | cut -c 4-
        exit 0
fi

if [ -r /home/buildhome.dat ]
then
        IFS= read -r BUILD_HOME < /home/buildhome.dat || true
fi

if [ -z "${BUILD_HOME:-}" ] || [ ! -d "${BUILD_HOME}" ]
then
        echo "ERROR: Invalid BUILD_HOME." >&2
        exit 1
fi

log_initial_status_script="${BUILD_HOME}/helpers/services/LogInitialStatusMessage.sh"

[ -x "${log_initial_status_script}" ] || log_initial_status_script="${BUILD_HOME}/utilities/processing/LogInitialStatusMessage.sh"

status()
{
        if [ -x "${log_initial_status_script}" ]
        then
                "${log_initial_status_script}" "$1"
        else
                echo "$1"
        fi
}

REFRESH_CACHE="${REFRESH_PKG_CACHE:-0}"
CACHE_TTL_DAYS="${PKG_CACHE_TTL_DAYS:-7}"
APT_ARCHIVES="/var/cache/apt/archives"
APT_LISTS="/var/lib/apt/lists"
TMP_CACHE="${BUILD_HOME}/runtime/tmp/nala-cache-$$"
APT_CONFIG="/etc/apt/apt.conf.d/99-keep-debs-$$"
LOCK_FILE="/run/lock/nala-wrapper.lock"

# Parse wrapper flags
while [ $# -gt 0 ]
do
        case "$1" in
                --refresh-cache)
                        REFRESH_CACHE=1
                        shift
                        ;;
                --cache-ttl)
                        CACHE_TTL_DAYS="$2"
                        shift 2
                        ;;
                *)
                        break
                        ;;
        esac
done

cleanup()
{
        rm -f "${APT_CONFIG}"
        rm -rf "${TMP_CACHE}"
}
trap cleanup EXIT HUP INT TERM

mkdir -p /run/lock "${BUILD_HOME}/runtime/tmp" "${TMP_CACHE}"

# Atomic process lock (automatically released even on kill -9)
exec 9>"${LOCK_FILE}"
flock -x 9
DS_OPS="${BUILD_HOME}/services/datastore/operations"
[ -d "${DS_OPS}" ] || DS_OPS="${BUILD_HOME}/providerscripts/datastore"

IS_INSTALL=0
BUNDLE_RESTORED=0

if [ "${1:-}" = "install" ]
then
        status "Preparing to install packages: $*"

    # Purge conflicting firewall persistence packages if installing ufw
    for arg in "$@"
    do
            case "${arg}" in
                    ufw|ufw=*)
                            if dpkg -s netfilter-persistent >/dev/null 2>&1 || dpkg -s iptables-persistent >/dev/null 2>&1
                            then
                                    status "Removing conflicting netfilter-persistent packages before installing ufw..."
                                    DEBIAN_FRONTEND=noninteractive apt-get purge -y netfilter-persistent iptables-persistent >/dev/null 2>&1 || true
                            fi
                            break
                            ;;
            esac
    done

    if [ -x "${DS_OPS}/MountDatastore.sh" ]
    then
            IS_INSTALL=1
            OS_CODENAME="$(awk -F= '/^VERSION_CODENAME=/{print $2}' /etc/os-release 2>/dev/null || echo linux)"
            OS_ARCH="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
            BUNDLE_FILE="${OS_CODENAME}-${OS_ARCH}-debs.tar.gz"

            printf 'APT::Keep-Downloaded-Packages "true";\n' > "${APT_CONFIG}"
            echo "man-db man-db/auto-update boolean false" | debconf-set-selections 2>/dev/null || true

            "${DS_OPS}/MountDatastore.sh" "software-cache" distributed >/dev/null 2>&1 || true

            if [ "${REFRESH_CACHE}" -eq 1 ]
            then
                    status "Cache refresh requested (--refresh-cache). Bypassing S3 cache and fetching from main repositories..."
            elif "${DS_OPS}/GetFromDatastore.sh" "software-cache" "${BUNDLE_FILE}" "${TMP_CACHE}" >/dev/null 2>&1 && \
                    [ -f "${TMP_CACHE}/${BUNDLE_FILE}" ]
    then
            # Single-pass extraction directly into staging directory
            tar -xzf "${TMP_CACHE}/${BUNDLE_FILE}" -C "${TMP_CACHE}" --no-same-owner 2>/dev/null || true
            CREATED_EPOCH="$(cat "${TMP_CACHE}/created_at" 2>/dev/null || echo 0)"
            NOW_EPOCH="$(date +%s)"
            AGE_DAYS=$(( (NOW_EPOCH - CREATED_EPOCH) / 86400 ))

            if [ "${CREATED_EPOCH}" -gt 0 ] && [ $((NOW_EPOCH - CREATED_EPOCH)) -le $((CACHE_TTL_DAYS * 86400)) ]
            then
                    cp -n "${TMP_CACHE}/archives/"*.deb "${APT_ARCHIVES}/" 2>/dev/null || true
                    find "${APT_LISTS}" -maxdepth 1 -type f -delete 2>/dev/null || true
                    cp -rf "${TMP_CACHE}/lists/"* "${APT_LISTS}/" 2>/dev/null || true
                    RESTORED_COUNT="$(find "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | wc -l | tr -d ' ')"
                    BUNDLE_RESTORED=1
                    status "S3 cache HIT (${BUNDLE_FILE}, age: ${AGE_DAYS}d/${CACHE_TTL_DAYS}d). Staged ${RESTORED_COUNT} cached .deb files."
            else
                    status "S3 cache EXPIRED (${BUNDLE_FILE}, age: ${AGE_DAYS}d > ${CACHE_TTL_DAYS}d). Fetching fresh packages from main repositories..."
            fi
    else
            status "S3 cache MISS (${BUNDLE_FILE}). Fetching packages from main repositories..."
            fi

        # Skip nala update completely on a valid S3 cache hit
        if [ "${BUNDLE_RESTORED}" -eq 0 ]
        then
                status "Updating package lists from main repositories..."
                DEBIAN_FRONTEND=noninteractive nala update < /dev/null
        fi
    fi
fi
BEFORE_COUNT="$(find "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | wc -l | tr -d ' ')"
RETRY=0
MAX_RETRIES=5

while [ "${RETRY}" -lt "${MAX_RETRIES}" ]
do
        RETRY=$((RETRY + 1))
        STATUS=0

        status "Executing nala (attempt ${RETRY}/${MAX_RETRIES})..."
        if [ -x /usr/bin/eatmydata ]
        then
                DEBIAN_FRONTEND=noninteractive /usr/bin/eatmydata nala "$@" < /dev/null || STATUS=$?
        else
                DEBIAN_FRONTEND=noninteractive nala "$@" < /dev/null || STATUS=$?
        fi

        if [ "${STATUS}" -eq 0 ]
        then
                AFTER_COUNT="$(find "${APT_ARCHIVES}" -maxdepth 1 -name '*.deb' | wc -l | tr -d ' ')"
                NEW_DOWNLOADS=$((AFTER_COUNT - BEFORE_COUNT))

                if [ "${IS_INSTALL}" -eq 1 ]
                then
                        if [ "${BUNDLE_RESTORED}" -eq 1 ] && [ "${NEW_DOWNLOADS}" -eq 0 ]
                        then
                                status "Installed packages from S3 cache (${BEFORE_COUNT} cached .deb files available, 0 downloaded from main repositories)."
                        elif [ "${BUNDLE_RESTORED}" -eq 1 ] && [ "${NEW_DOWNLOADS}" -gt 0 ]
                        then
                                status "Installed packages using hybrid S3 cache + main repositories (${BEFORE_COUNT} cached, ${NEW_DOWNLOADS} newly downloaded from main repositories)."
                        else
                                status "Installed packages from main repositories (${NEW_DOWNLOADS} .deb files downloaded)."
                        fi
                fi

        # Upload bundle only if new .deb files were downloaded
        if [ "${IS_INSTALL}" -eq 1 ] && [ "${AFTER_COUNT}" -gt 0 ] && \
                { [ "${BUNDLE_RESTORED}" -eq 0 ] || [ "${AFTER_COUNT}" -gt "${BEFORE_COUNT}" ]; }
        then
                status "Packaging ${AFTER_COUNT} .deb files and apt lists into ${BUNDLE_FILE} for S3 software-cache..."
                mkdir -p "${TMP_CACHE}/upload/archives" "${TMP_CACHE}/upload/lists"
                date +%s > "${TMP_CACHE}/upload/created_at"
                cp -f "${APT_ARCHIVES}/"*.deb "${TMP_CACHE}/upload/archives/" 2>/dev/null || true
                cp -rf "${APT_LISTS}/"* "${TMP_CACHE}/upload/lists/" 2>/dev/null || true
                rm -rf "${TMP_CACHE}/upload/lists/partial" "${TMP_CACHE}/upload/lists/lock"

                tar -czf "${TMP_CACHE}/${BUNDLE_FILE}" -C "${TMP_CACHE}/upload" created_at archives lists
                if "${DS_OPS}/PutToDatastore.sh" "software-cache" "${TMP_CACHE}/${BUNDLE_FILE}" root distributed yes
                then
                        status "Successfully uploaded ${BUNDLE_FILE} to S3 software-cache."
                else
                        status "Warning: Cache upload failed for ${BUNDLE_FILE}."
                fi
        fi

        status "Nala command completed successfully."
        exit 0
        fi

        status "Warning: Nala failed (attempt ${RETRY}/${MAX_RETRIES}, exit code: ${STATUS}). Repairing and retrying..."
        if [ "${IS_INSTALL}" -eq 1 ] && [ "${BUNDLE_RESTORED}" -eq 1 ]
        then
                status "Restored cache may be stale. Refreshing package lists from main repositories..."
                BUNDLE_RESTORED=0
                DEBIAN_FRONTEND=noninteractive nala update < /dev/null || true
        fi

        dpkg --configure -a >/dev/null 2>&1 || true
        if [ "${RETRY}" -lt "${MAX_RETRIES}" ]
        then
                sleep 5
        fi
done

status "Error: Nala failed after ${MAX_RETRIES} attempts."
exit "${STATUS}"
