#!/bin/sh
#: Name:        PutCacheBundle.sh
#: Purpose:     Uploads a packaged .deb archive bundle to S3 software-cache.
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.1
###################################################################################
set -e

SOURCE_FILE="${1}"

HOME="$("${CAT:-/bin/cat}" /home/homedir.dat 2>/dev/null || "${CAT:-/bin/cat}" /home/buildhome.dat)"
DS_OPS="${HOME}/providerscripts/datastore"
[ -d "${DS_OPS}" ] || DS_OPS="${HOME}/services/datastore/operations"

"${DS_OPS}/PutToDatastore.sh" "software-cache" "${SOURCE_FILE}" root distributed yes
