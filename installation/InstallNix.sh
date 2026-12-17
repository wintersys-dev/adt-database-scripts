#!/bin/sh
set -e

if ! command -v nix >/dev/null 2>&1; then
    echo "Installing Nix..."

    wget -qO- https://nixos.org/nix/install | sh -s -- --daemon
else
    echo "Nix is already installed."
fi

if [ -r /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]
then
	. /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
elif [ -r /root/.nix-profile/etc/profile.d/nix.sh ]
then
	. /root/.nix-profile/etc/profile.d/nix.sh
fi
