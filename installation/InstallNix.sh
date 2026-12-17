#!/bin/sh
set -e

if ! command -v nix >/dev/null 2>&1; then
    echo "Installing Nix..."

    wget -qO- https://nixos.org/nix/install | sh -s -- --daemon
else
    echo "Nix is already installed."
fi
