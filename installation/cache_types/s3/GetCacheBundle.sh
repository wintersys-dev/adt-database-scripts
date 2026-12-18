#!/bin/sh
#: Name:        GetCacheBundle.sh
#: Purpose:     Retrieves a cached .deb archive bundle from S3 software-cache.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.1
###################################################################################
set -e

BUNDLE_FILE="${1}"
DEST_DIR="${2}"

HOME="$("${CAT:-/bin/cat}" /home/homedir.dat 2>/dev/null || "${CAT:-/bin/cat}" /home/buildhome.dat)"
DS_OPS="${HOME}/providerscripts/datastore"
[ -d "${DS_OPS}" ] || DS_OPS="${HOME}/services/datastore/operations"

"${DS_OPS}/GetFromDatastore.sh" "software-cache" "${BUNDLE_FILE}" "${DEST_DIR}" >/dev/null 2>&1
[ -f "${DEST_DIR}/${BUNDLE_FILE}" ]
