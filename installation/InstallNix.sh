#!/bin/sh
set -eu

if ! command -v nix >/dev/null 2>&1; then
    echo "Installing Nix..."

    wget -qO- https://nixos.org/nix/install | sh -s -- --daemon
else
    echo "Nix is already installed."
fi
