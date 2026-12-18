#!/bin/sh
#: Name:        InitCache.sh
#: Purpose:     Mounts the S3 software-cache datastore for nala_wrapper.sh.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.1
###################################################################################
set -e

HOME="$("${CAT:-/bin/cat}" /home/homedir.dat 2>/dev/null || "${CAT:-/bin/cat}" /home/buildhome.dat)"
DS_OPS="${HOME}/providerscripts/datastore"
[ -d "${DS_OPS}" ] || DS_OPS="${HOME}/services/datastore/operations"

[ -x "${DS_OPS}/MountDatastore.sh" ] && "${DS_OPS}/MountDatastore.sh" "software-cache" distributed >/dev/null 2>&1 || true
