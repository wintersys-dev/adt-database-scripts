#!/bin/sh
set -eu

# ==================================================
# Fast, resilient, idempotent wrapper for Nala / apt-get
# with unattended-upgrades / apt-daily protection
# ==================================================

LOCK_FILE="/run/lock/nala-wrapper.lock"
MAX_RETRIES=5
RETRY_DELAY=5
EXTERNAL_LOCK_TIMEOUT=180

if [ "$#" -eq 0 ]; then
        echo "Usage: $0 <nala-args...>" >&2
        exit 1
fi

# Select nala if available, otherwise fall back to apt-get
if command -v nala >/dev/null 2>&1; then
        PKG_MGR="nala"
else
        PKG_MGR="apt-get"
fi

# Use eatmydata if available to bypass slow fsync() calls during dpkg extraction
RUN_PREFIX=""
if command -v eatmydata >/dev/null 2>&1; then
        RUN_PREFIX="eatmydata"
fi

# 1. Acquire atomic wrapper lock
mkdir -p /run/lock
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
        echo "Waiting for another wrapper instance to complete..."
        flock -x 9
fi

# 2. Disable background apt-daily / unattended-upgrades timers permanently so they never fire mid-provision or on cloned snapshots
if command -v systemctl >/dev/null 2>&1; then
        systemctl disable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1 || true
fi

# 3. Wait up to 180s for any already-running apt-daily / unattended-upgrades process to finish
if [ -e /var/lib/dpkg/lock-frontend ]; then
        exec 8>/var/lib/dpkg/lock-frontend
        if ! flock -n 8; then
                echo "Waiting for background apt/unattended-upgrades process to release dpkg lock..."
                if ! flock -w "$EXTERNAL_LOCK_TIMEOUT" -x 8; then
                        echo "ERROR: Timed out waiting for /var/lib/dpkg/lock-frontend after ${EXTERNAL_LOCK_TIMEOUT}s." >&2
                        exit 1
                fi
        fi
        exec 8>&-
fi

# 4. Repair any interrupted dpkg state before starting
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
export INITRD=No

if command -v debconf-set-selections >/dev/null 2>&1; then
        printf 'man-db man-db/auto-update boolean false\n' | debconf-set-selections 2>/dev/null || true
fi

$RUN_PREFIX dpkg --configure -a </dev/null >/dev/null 2>&1 || true

# Map nala-specific subcommands when falling back to apt-get
if [ "$PKG_MGR" = "apt-get" ] && [ "$1" = "full-upgrade" ]; then
        shift
        set -- dist-upgrade "$@"
fi

# Ensure -y is passed for mutating actions so stdin EOF never aborts a prompt
AUTO_YES=""
case "$1" in
        install|upgrade|dist-upgrade|full-upgrade|remove|purge|autoremove)
                case " $* " in
                        *" -y "*|*" --yes "*|*" --assume-yes "*) ;;
                        *) AUTO_YES="-y" ;;
                esac
                ;;
esac

# 5. Execute package manager with safe argument forwarding and self-healing retries
ATTEMPT=1
LAST_STATUS=1

while [ "$ATTEMPT" -le "$MAX_RETRIES" ]; do
        echo "Executing: ${PKG_MGR} $* (attempt ${ATTEMPT}/${MAX_RETRIES})"
        LAST_STATUS=0

        case "$1" in
                install|upgrade|dist-upgrade|full-upgrade)
                        $RUN_PREFIX "$PKG_MGR" "$@" $AUTO_YES \
                                -o Dpkg::Options::="--force-confdef" \
                                -o Dpkg::Options::="--force-confold" \
                                </dev/null || LAST_STATUS=$?
                        ;;
                *)
                        $RUN_PREFIX "$PKG_MGR" "$@" $AUTO_YES </dev/null || LAST_STATUS=$?
                        ;;
        esac

        if [ "$LAST_STATUS" -eq 0 ]; then
                exit 0
        fi

        echo "Warning: '${PKG_MGR} $*' failed (attempt ${ATTEMPT}/${MAX_RETRIES}, exit code: ${LAST_STATUS})." >&2

        if [ "$ATTEMPT" -lt "$MAX_RETRIES" ]; then
                echo "Repairing dpkg state and refreshing package lists before retry..." >&2
                $RUN_PREFIX dpkg --configure -a </dev/null >/dev/null 2>&1 || true
                "$PKG_MGR" update </dev/null >/dev/null 2>&1 || true
                sleep "$RETRY_DELAY"
        fi

        ATTEMPT=$((ATTEMPT + 1))
done

echo "ERROR: '${PKG_MGR} $*' failed after ${MAX_RETRIES} attempts." >&2
exit "$LAST_STATUS"

