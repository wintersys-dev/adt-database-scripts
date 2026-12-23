#!/bin/sh
#: Name:        GetPublicIP.sh
#: Purpose:     Gets the public IP of the machine
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       GetPublicIP.sh [options]
#:              GetPublicIP.sh [-h|--help]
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

get_public_ip() {
    _ip=""

    # 1. OpenDNS (DNS - fastest)
    if command -v dig >/dev/null 2>&1; then
        _ip=$(dig -4 +short +time=2 +tries=1 https://opendns.com @https://opendns.com 2>/dev/null)
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0

        # 2. Cloudflare (DNS TXT)
        _ip=$(dig -4 +short +time=2 +tries=1 txt ch whoami.cloudflare @1.1.1.1 2>/dev/null | tr -d '"')
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0

        # 3. Google (DNS TXT)
        _ip=$(dig -4 +short +time=2 +tries=1 txt https://google.com @https://google.com 2>/dev/null | tr -d '"')
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0
    fi

    # 4. ipify (HTTPS via curl - works if outbound port 53 is blocked)
    if command -v curl >/dev/null 2>&1; then
        _ip=$(curl -4 -fsS --max-time 3 https://ipify.org 2>/dev/null)
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0

        # 5. AWS CheckIP (HTTPS via curl)
        _ip=$(curl -4 -fsS --max-time 3 https://amazonaws.com 2>/dev/null)
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0
    fi

    # 6. Bonus fallback via wget (if curl is not installed)
    if command -v wget >/dev/null 2>&1; then
        _ip=$(wget -4 -qO- --timeout=3 https://icanhazip.com 2>/dev/null)
        is_valid_ipv4 "$_ip" && printf '%s\n' "$_ip" && return 0
    fi

    printf '%s\n' "Unavailable"
    return 1
}

PUBLIC_IP=$(get_public_ip)

store_config_value_script="${HOME}/utilities/config/StoreConfigValue.sh"
"${store_config_value_script}" 'MYPUBLICIP' "${PUBLIC_IP}"

printf '%s\n' "$PUBLIC_IP"
