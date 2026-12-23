#!/bin/sh
#: Name:        GetIP.sh
#: Purpose:     Wintersys Agile Deployment Toolkit script (GetIP.sh).
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       GetIP.sh [options]
#:              GetIP.sh [-h|--help]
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
############################################################################
set -e

is_valid_ipv4() {
    case "$1" in
        ""|*[!0-9.]*|*..*|.*|*.) return 1 ;;
    esac
    printf '%s\n' "$1" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$'
}

get_private_ip() {
    _ip=""

    # 1. Primary outbound route via iproute2 (picks exact default NIC)
    if command -v ip >/dev/null 2>&1; then
        _ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if ($i=="src") print $(i+1); exit}')
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0

        # 2. First global non-loopback IPv4 via iproute2 (works without a default gateway)
        _ip=$(ip -4 -o addr show scope global 2>/dev/null | awk '!/docker|veth|br-|virbr/ {split($4, a, "/"); print a[1]; exit}')
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0
    fi

    # 3. hostname -I (common on Debian/Ubuntu)
    if command -v hostname >/dev/null 2>&1; then
        _ip=$(hostname -I 2>/dev/null | awk '{for(i=1;i<=NF;i++) if ($i !~ /^127\./ && $i !~ /:/) {print $i; exit}}')
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0
    fi

    # 4. Legacy ifconfig (for older systems or BusyBox without iproute2)
    if command -v ifconfig >/dev/null 2>&1; then
        _ip=$(ifconfig 2>/dev/null | awk '/inet / {gsub("addr:", "", $2); if ($2 !~ /^127\./) {print $2; exit}}')
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0
    fi

    # 5. NSS /etc/hosts hostname resolution (last resort)
    if command -v getent >/dev/null 2>&1; then
        _ip=$(getent ahostsv4 "$(uname -n)" 2>/dev/null | awk '$1 !~ /^127\./ {print $1; exit}')
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0
    fi

    printf '%s\n' "Unavailable"
    return 1
}

PRIVATE_IP=$(get_private_ip)

store_config_value_script="${HOME}/utilities/config/StoreConfigValue.sh"
"${store_config_value_script}" 'MYIP' "${PRIVATE_IP}"

printf '%s\n' "$PRIVATE_IP"
