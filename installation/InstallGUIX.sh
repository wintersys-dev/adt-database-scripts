
#!/usr/bin/env bash
set -euo pipefail

echo "Installing GNU Guix on Debian..."

# Must run as a normal user
if [[ $EUID -eq 0 ]]; then
    echo "Please run as a normal user, not root."
    exit 1
fi

# Install prerequisites
sudo apt-get update

sudo apt-get install -y \
    bash \
    gnupg \
    tar \
    wget \
    xz-utils \
    ca-certificates

# Download official Guix installer
cd /tmp

wget -O guix-install.sh \
    https://guix.gnu.org/guix-install.sh

chmod +x guix-install.sh

# Install Guix
sudo ./guix-install.sh

echo "Guix installation completed."

# Configure current shell
GUIX_PROFILE="$HOME/.config/guix/current"

if [[ -f "$GUIX_PROFILE/etc/profile" ]]; then
    source "$GUIX_PROFILE/etc/profile"
fi

# Verify installation
if command -v guix >/dev/null 2>&1; then
    guix --version
else
    echo "Guix installed. Log out and back in to initialise your environment."
fi

echo "Installation finished."
