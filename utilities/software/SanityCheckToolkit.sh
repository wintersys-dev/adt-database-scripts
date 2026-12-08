#!/bin/sh
#: Name:        SanityCheckToolkit.sh
#: Purpose:     Check the toolkit for errors
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       SanityCheckToolkit.sh [options]
#:              SanityCheckToolkit.sh [-h|--help]
###################################################################################
# License Agreement:
# This file is part of The Wintersys Agile Deployment Toolkit.
# The Agile Deployment Toolkit is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
# The Agile Deployment Toolkit is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# You should have received a copy of the GNU General Public License
# along with The Agile Deployment Toolkit.  If not, see <http://gnu.org>.
############################################################################

#!/bin/sh
#: Name:        SanityCheckToolkit.sh
#: Purpose:     Check the toolkit for errors
#: Author:      Peter Winter
#: Date:        16/12/2026
#: Version:     1.0
#:
#: Usage:       SanityCheckToolkit.sh [options]
#:              SanityCheckToolkit.sh [-h|--help]
###################################################################################
# License Agreement:
# This file is part of The Wintersys Agile Deployment Toolkit.
# The Agile Deployment Toolkit is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
# The Agile Deployment Toolkit is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# You should have received a copy of the GNU General Public License
# along with The Agile Deployment Toolkit.  If not, see <http://gnu.org>.
############################################################################
set -e

HOME="$(cat /home/homedir.dat)"
[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
	"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
	exit 0
fi

extract_config_value_script="${HOME}/utilities/config/ExtractConfigValue.sh"
install_shellcheck_script="${HOME}/installation/InstallShellcheck.sh"

if ! command -v shellcheck >/dev/null 2>&1
then
	BUILDOS="$("${extract_config_value_script}" 'BUILDOS')"
	"${install_shellcheck_script}" "${BUILDOS}"
fi

if command -v shellcheck >/dev/null 2>&1
then
	"${FIND}" "${HOME}" \( -path '*/.git' -o -path "${HOME}/runtime" \) -prune -o -type f -name '*.sh' -exec shellcheck -s sh -S error {} +
fi

