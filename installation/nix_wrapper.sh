#!/bin/sh
#: Name:        nix_wrapper.sh
#: Purpose:     Wintersys Agile Deployment Toolkit wrapper for Nix with pluggable machine-specific /nix store caching and atomic process locking.
#: Author:      Peter Winter
#: Date:        17/12/2026
#: Version:     1.1
#:
#: Usage:       nix_wrapper.sh [--cache-driver <driver>] [--machine-type <type>] [--refresh-cache] [--cache-ttl <days>] install <pkg1> [pkg2...]
#:              nix_wrapper.sh [-h|--help]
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
        "${GREP:-/bin/grep}" '^#:' "$0" | "${CUT:-/usr/bin/cut}" -c 4-
        exit 0
fi

if [ -r /home/homedir.dat ]
then
        IFS= read -r HOME < /home/homedir.dat || true
        [ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"
fi

if [ -z "${HOME:-}" ] || [ ! -d "${HOME}" ]
then
        "${ECHO:-/bin/echo}" "ERROR: Invalid HOME." >&2
        exit 1
fi

CACHE_DRIVER="s3"
REFRESH_CACHE="${REFRESH_PKG_CACHE:-0}"
CACHE_TTL_DAYS="${PKG_CACHE_TTL_DAYS:-7}"
MACHINE_TYPE="${PKG_MACHINE_TYPE:-}"
TMP_CACHE="${HOME}/runtime/tmp/nix-cache-$$"
HYDRATED_FLAG="${HOME}/runtime/NIX_CACHE_HYDRATED"
LOCK_FILE="/run/lock/nix-wrapper.lock"

# Parse wrapper flags regardless of position
ARG_COUNT=$#
I=0
while [ "${I}" -lt "${ARG_COUNT}" ]
do
        ARG="$1"
        shift
        I=$((I + 1))

        case "${ARG}" in
                --cache-driver)
                        CACHE_DRIVER="$1"
                        shift
                        I=$((I + 1))
                        ;;
                --machine-type)
                        MACHINE_TYPE="$1"
                        shift
                        I=$((I + 1))
                        ;;
                --refresh-cache)
                        REFRESH_CACHE=1
                        ;;
                --cache-ttl)
                        CACHE_TTL_DAYS="$1"
                        shift
                        I=$((I + 1))
                        ;;
                *)
                        set -- "$@" "${ARG}"
                        ;;
        esac
done

cleanup()
{
        "${RM:-/bin/rm}" -rf "${TMP_CACHE}"
}
trap cleanup EXIT HUP INT TERM

"${MKDIR:-/bin/mkdir}" -p /run/lock "${HOME}/runtime/tmp" "${TMP_CACHE}"

exec 9>"${LOCK_FILE}"
"${FLOCK:-/usr/bin/flock}" -x 9
DRIVER_DIR="${HOME}/installation/cache_drivers/${CACHE_DRIVER}"
IS_INSTALL=0
BUNDLE_RESTORED=0
ALREADY_HYDRATED=0

if [ "${1:-}" = "install" ]
then
        IS_INSTALL=1
        shift
        "${ECHO:-/bin/echo}" "Preparing to install Nix packages (driver: ${CACHE_DRIVER}): $*"

        if [ "${CACHE_DRIVER}" != "none" ] && [ -x "${DRIVER_DIR}/InitCache.sh" ] && [ -x "${DRIVER_DIR}/GetCacheBundle.sh" ]
        then
                OS_CODENAME="$("${AWK:-/usr/bin/awk}" -F= '/^VERSION_CODENAME=/{print $2}' /etc/os-release 2>/dev/null || "${ECHO:-/bin/echo}" linux)"
                OS_ARCH="$("${DPKG:-/usr/bin/dpkg}" --print-architecture 2>/dev/null || "${ECHO:-/bin/echo}" amd64)"

                if [ -n "${MACHINE_TYPE}" ]
                then
                        "${MKDIR:-/bin/mkdir}" -p "${HOME}/runtime"
                        "${PRINTF:-/usr/bin/printf}" "%s\n" "${MACHINE_TYPE}" > "${HOME}/runtime/MACHINE_TYPE"
                elif [ -r "${HOME}/runtime/MACHINE_TYPE" ]
                then
                        MACHINE_TYPE="$("${CAT:-/bin/cat}" "${HOME}/runtime/MACHINE_TYPE")"
                elif [ ! -f /home/homedir.dat ] && [ -f /home/buildhome.dat ]
                then
                        MACHINE_TYPE="database"
                else
                        MACHINE_TYPE="$("${HOSTNAME:-/bin/hostname}" -s | "${AWK:-/usr/bin/awk}" -F'-' '{print $1}' | "${SED:-/bin/sed}" 's/[^a-zA-Z0-9_-]//g')"
                fi
                [ -z "${MACHINE_TYPE}" ] && MACHINE_TYPE="database"

                BUNDLE_FILE="${OS_CODENAME}-${OS_ARCH}-${MACHINE_TYPE}-nix.tar.gz"
                "${DRIVER_DIR}/InitCache.sh" || true

                if [ "${REFRESH_CACHE}" -eq 1 ]
                then
                        "${RM:-/bin/rm}" -f "${HYDRATED_FLAG}"
                        "${ECHO:-/bin/echo}" "Nix cache refresh requested (--refresh-cache). Bypassing ${CACHE_DRIVER} cache..."
                elif [ -f "${HYDRATED_FLAG}" ]
                then
                        ALREADY_HYDRATED=1
                        "${ECHO:-/bin/echo}" "Nix cache already hydrated on this machine (${HYDRATED_FLAG}). Skipping duplicate ${BUNDLE_FILE} download."
                elif "${DRIVER_DIR}/GetCacheBundle.sh" "${BUNDLE_FILE}" "${TMP_CACHE}" && [ -f "${TMP_CACHE}/${BUNDLE_FILE}" ]
                then
                        "${TAR:-/bin/tar}" -xzf "${TMP_CACHE}/${BUNDLE_FILE}" -C "${TMP_CACHE}" --no-same-owner created_at 2>/dev/null || true
                        CREATED_EPOCH="$("${CAT:-/bin/cat}" "${TMP_CACHE}/created_at" 2>/dev/null || "${ECHO:-/bin/echo}" 0)"
                        NOW_EPOCH="$("${DATE:-/bin/date}" +%s)"
                        AGE_DAYS=$(( (NOW_EPOCH - CREATED_EPOCH) / 86400 ))

                        if [ "${CREATED_EPOCH}" -gt 0 ] && [ $((NOW_EPOCH - CREATED_EPOCH)) -le $((CACHE_TTL_DAYS * 86400)) ]
                        then
                                "${ECHO:-/bin/echo}" "Nix cache HIT [${CACHE_DRIVER}] (${BUNDLE_FILE}, age: ${AGE_DAYS}d/${CACHE_TTL_DAYS}d). Extracting /nix store..."
                                "${TAR:-/bin/tar}" -xzf "${TMP_CACHE}/${BUNDLE_FILE}" -C / --no-same-owner nix root/.nix-profile root/.nix-defexpr 2>/dev/null || true
                                BUNDLE_RESTORED=1
                        else
                                "${ECHO:-/bin/echo}" "Nix cache EXPIRED [${CACHE_DRIVER}] (${BUNDLE_FILE}, age: ${AGE_DAYS}d > ${CACHE_TTL_DAYS}d). Fetching fresh packages..."
                        fi
                else
                        "${ECHO:-/bin/echo}" "Nix cache MISS [${CACHE_DRIVER}] (${BUNDLE_FILE}). Fetching packages from nixpkgs..."
                fi
        fi
fi
NIX_PROFILE_BIN="/root/.nix-profile/bin"
export PATH="${NIX_PROFILE_BIN}:/nix/var/nix/profiles/default/bin:${PATH}"

# Bootstrap Nix in single-user mode if not already installed or restored from cache
if [ ! -x "${NIX_PROFILE_BIN}/nix" ] && [ ! -x /nix/var/nix/profiles/default/bin/nix ]
then
        "${ECHO:-/bin/echo}" "Bootstrapping Nix package manager..."
        "${CURL:-/usr/bin/curl}" -fsSL https://nixos.org -o "${TMP_CACHE}/install-nix.sh"
        USER=root HOME=/root "${SH:-/bin/sh}" "${TMP_CACHE}/install-nix.sh" --no-daemon </dev/null
        [ -r /root/.nix-profile/etc/profile.d/nix.sh ] && . /root/.nix-profile/etc/profile.d/nix.sh
fi

NIX_BIN="$(command -v nix || "${ECHO:-/bin/echo}" "${NIX_PROFILE_BIN}/nix")"
BEFORE_STORE_COUNT="$("${FIND:-/usr/bin/find}" /nix/store -maxdepth 1 -mindepth 1 2>/dev/null | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"

if ! getent group nixbld >/dev/null 2>&1
then
        "${MKDIR:-/bin/mkdir}" -p /etc/nix
        "${GREP:-/bin/grep}" -v '^build-users-group' /etc/nix/nix.conf > /etc/nix/nix.conf.tmp 2>/dev/null || true
        "${ECHO:-/bin/echo}" "build-users-group =" >> /etc/nix/nix.conf.tmp
        "${MV:-/bin/mv}" -f /etc/nix/nix.conf.tmp /etc/nix/nix.conf
fi


if [ "${IS_INSTALL}" -eq 1 ] && [ $# -gt 0 ]
then
        for pkg in "$@"
        do
                case "${pkg}" in
                        nixpkgs#*)  FLAKE_REF="${pkg}" ;;
                        nixpkgs.*)  FLAKE_REF="nixpkgs#${pkg#nixpkgs.}" ;;
                        *)          FLAKE_REF="nixpkgs#${pkg}" ;;
                esac

                "${ECHO:-/bin/echo}" "Installing Nix package: ${FLAKE_REF}..."
                if [ "${BUNDLE_RESTORED}" -eq 1 ]
                then
                        USER=root HOME=/root "${NIX_BIN}" --extra-experimental-features "nix-command flakes" profile add --offline "${FLAKE_REF}" </dev/null || \
                                USER=root HOME=/root "${NIX_BIN}" --extra-experimental-features "nix-command flakes" profile add "${FLAKE_REF}" </dev/null
                else
                        USER=root HOME=/root "${NIX_BIN}" --extra-experimental-features "nix-command flakes" profile add "${FLAKE_REF}" </dev/null
                fi
        done

        # Symlink all installed Nix binaries into /usr/local/bin so standard scripts find them
        if [ -d "${NIX_PROFILE_BIN}" ]
        then
                for bin_file in "${NIX_PROFILE_BIN}"/*
                do
                        [ -e "${bin_file}" ] || continue
                        bin_name="$("${BASENAME:-/usr/bin/basename}" "${bin_file}")"
                        "${LN:-/bin/ln}" -sf "${bin_file}" "/usr/local/bin/${bin_name}"
                done
        fi

        AFTER_STORE_COUNT="$("${FIND:-/usr/bin/find}" /nix/store -maxdepth 1 -mindepth 1 2>/dev/null | "${WC:-/usr/bin/wc}" -l | "${TR:-/usr/bin/tr}" -d ' ')"
        "${MKDIR:-/bin/mkdir}" -p "${HOME}/runtime"
        "${TOUCH:-/bin/touch}" "${HYDRATED_FLAG}"

        if [ "${CACHE_DRIVER}" != "none" ] && [ -x "${DRIVER_DIR}/PutCacheBundle.sh" ] && \
                { [ "${BUNDLE_RESTORED}" -eq 0 ] || [ "${AFTER_STORE_COUNT}" -gt "${BEFORE_STORE_COUNT}" ]; }
        then
                "${ECHO:-/bin/echo}" "Running Nix store garbage collection and packaging ${BUNDLE_FILE} for ${CACHE_DRIVER} cache..."
                USER=root HOME=/root "${NIX_BIN}" --extra-experimental-features "nix-command flakes" store gc >/dev/null 2>&1 || true
                "${DATE:-/bin/date}" +%s > "${TMP_CACHE}/created_at"

                "${TAR:-/bin/tar}" -czf "${TMP_CACHE}/${BUNDLE_FILE}" -C "${TMP_CACHE}" created_at -C / nix root/.nix-profile root/.nix-defexpr 2>/dev/null || true
                if "${DRIVER_DIR}/PutCacheBundle.sh" "${TMP_CACHE}/${BUNDLE_FILE}"
                then
                        "${ECHO:-/bin/echo}" "Successfully stored ${BUNDLE_FILE} via ${CACHE_DRIVER} cache driver."
                else
                        "${ECHO:-/bin/echo}" "Warning: Nix cache store failed for ${BUNDLE_FILE}."
                fi
        fi
fi

"${ECHO:-/bin/echo}" "Nix command completed successfully."
exit 0
