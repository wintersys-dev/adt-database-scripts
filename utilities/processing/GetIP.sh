#!/bin/sh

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
