sh
#!/bin/sh
set -eu

# ==================================================
# MariaDB binary installer for Debian / Ubuntu
# ==================================================

MARIADB_VERSION=""
MARIADB_PORT="3306"
BIND_ADDRESS="127.0.0.1"

# ==================================================
# Argument parsing
# ==================================================

usage() {
    cat <<EOF
Usage: $0 --version VERSION [OPTIONS]

Required:
  --version VERSION       MariaDB version to install

Optional:
  --port PORT             MariaDB port (default: 3306)
  --bind-address ADDRESS  Bind address (default: 127.0.0.1)
  -h, --help              Show help

Examples:
  $0 --version 11.8.10
  $0 --version 11.8.10 --port 3307
  $0 --version 11.8.10 --port 3307 --bind-address 0.0.0.0
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing version argument." >&2
                exit 1
            }
            MARIADB_VERSION="$2"
            shift 2
            ;;
        --port)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing port argument." >&2
                exit 1
            }
            MARIADB_PORT="$2"
            shift 2
            ;;
        --bind-address)
            [ "$#" -ge 2 ] || {
                echo "ERROR: Missing bind-address argument." >&2
                exit 1
            }
            BIND_ADDRESS="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

# ==================================================
# Validate arguments
# ==================================================

[ -n "$MARIADB_VERSION" ] || {
    echo "ERROR: --version is required." >&2
    usage >&2
    exit 1
}

case "$MARIADB_VERSION" in
    *[!0-9.]*|""|.*|*.|*..*)
        echo "ERROR: Invalid MariaDB version." >&2
        exit 1
        ;;
esac

case "$MARIADB_PORT" in
    ""|*[!0-9]*|0*)
        echo "ERROR: Invalid port." >&2
        exit 1
        ;;
esac

[ "${#MARIADB_PORT}" -le 5 ] || {
    echo "ERROR: Port must be between 1 and 65535." >&2
    exit 1
}

[ "$MARIADB_PORT" -le 65535 ] || {
    echo "ERROR: Port must be between 1 and 65535." >&2
    exit 1
}

case "$BIND_ADDRESS" in
    ""|*[!0123456789abcdefABCDEF:.]*)
        echo "ERROR: Invalid bind address." >&2
        exit 1
        ;;
esac

# ==================================================
# Root and platform checks
# ==================================================

[ "$(id -u)" -eq 0 ] || {
    echo
