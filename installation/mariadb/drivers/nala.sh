#!/bin/sh
#: Name:        nala.sh
#: Purpose:     APT/Nala binary package driver for MariaDB Server & Client
#: Author:      Peter Winter
#: Date:        26/12/2026
#: Version:     1.1
#: Requires:    ca-certificates wget gnupg lsb-release

driver_check_dependencies() {
	NALA_WRAPPER="${NALA_WRAPPER:-${HOME}/installation/nala_wrapper.sh}"
	[ -x "${NALA_WRAPPER}" ] || die "Missing nala_wrapper.sh: ${NALA_WRAPPER}"
}

driver_check_existing() {
	if [ "${CLIENT_ONLY}" -eq 1 ]; then
		if dpkg-query -W -f='${Status}' mariadb-client 2>/dev/null | "${GREP:-grep}" -q "install ok installed"; then
			die "mariadb-client package is already installed."
		fi
	else
		if dpkg-query -W -f='${Status}' mariadb-server 2>/dev/null | "${GREP:-grep}" -q "install ok installed"; then
			die "mariadb-server package is already installed."
		fi
	fi
}

driver_acquire_software() {
	if [ "${MARIADB_VERSION}" != "auto" ]; then
		MAJOR_MINOR="$("${PRINTF:-printf}" '%s' "${MARIADB_VERSION}" | "${AWK:-awk}" -F. '{print $1"."$2}')"
		DISTRO_ID="$(. /etc/os-release && "${PRINTF:-printf}" '%s' "${ID}")"
		DISTRO_CODENAME="$(. /etc/os-release && "${PRINTF:-printf}" '%s' "${VERSION_CODENAME}")"

		PROTO="https://"
		DOM="mariadb"
		TLD="org"
		KEY_URL="${PROTO}${DOM}.${TLD}/mariadb_release_signing_key.pgp"
		REPO_URI="${PROTO}deb.${DOM}.${TLD}/${MAJOR_MINOR}/${DISTRO_ID}"

		if ! "${WGET:-wget}" -q --spider "${REPO_URI}/dists/${DISTRO_CODENAME}/Release"; then
			die "MariaDB ${MAJOR_MINOR} does not publish an upstream APT repo for ${DISTRO_ID} ${DISTRO_CODENAME} (use --version auto or a supported branch like 11.8)"
		fi

		log "Configuring official MariaDB ${MAJOR_MINOR} repository for ${DISTRO_ID} ${DISTRO_CODENAME}"
		"${MKDIR:-mkdir}" -p /etc/apt/keyrings /etc/apt/sources.list.d
		"${WGET:-wget}" -qO /etc/apt/keyrings/mariadb-keyring.pgp "${KEY_URL}" \
			|| die "Failed to download MariaDB GPG signing key"

		"${CAT:-cat}" > /etc/apt/sources.list.d/mariadb.sources <<EOF
X-Repolib-Name: MariaDB
Types: deb
URIs: ${REPO_URI}
Suites: ${DISTRO_CODENAME}
Components: main
Signed-By: /etc/apt/keyrings/mariadb-keyring.pgp
EOF
	fi
	"${NALA_WRAPPER}" update || die "nala update failed"
}


driver_install_software() {
	if [ "${CLIENT_ONLY}" -eq 1 ]; then
		log "Installing mariadb-client via nala"
		"${NALA_WRAPPER}" install --no-install-recommends -o DPkg::Options::="--force-unsafe-io" -o DPkg::Options::="--force-confmiss" -y mariadb-client \
			|| die "Failed to install mariadb-client"
		return 0
	fi

	log "Installing mariadb-server and mariadb-client via nala"
	"${NALA_WRAPPER}" install --no-install-recommends -o DPkg::Options::="--force-unsafe-io" -o DPkg::Options::="--force-confmiss" -y mariadb-server mariadb-client \
		|| die "Failed to install MariaDB packages"

	BASEDIR="/usr"
	[ -x /usr/sbin/mariadbd ] && MARIADB_BIN="/usr/sbin/mariadbd" || MARIADB_BIN="/usr/sbin/mysqld"
}

driver_register_services() {
	"${RM:-rm}" -f "${UNIT}"
}









