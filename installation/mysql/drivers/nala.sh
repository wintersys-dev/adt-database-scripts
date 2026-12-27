#!/bin/sh
#: Name:        nala.sh
#: Purpose:     APT/Nala binary package driver for Oracle MySQL Server & Client
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     1.1
#: Requires:    ca-certificates wget gnupg lsb-release

driver_check_dependencies() {
	NALA_WRAPPER="${NALA_WRAPPER:-${HOME}/installation/nala_wrapper.sh}"
	[ -x "${NALA_WRAPPER}" ] || die "Missing nala_wrapper.sh: ${NALA_WRAPPER}"
}

driver_check_existing() {
	if [ "${CLIENT_ONLY}" -eq 1 ]; then
		if dpkg-query -W -f='${Status}' mysql-client 2>/dev/null | "${GREP:-grep}" -q "install ok installed" \
			|| dpkg-query -W -f='${Status}' default-mysql-client 2>/dev/null | "${GREP:-grep}" -q "install ok installed"; then
			die "MySQL client package is already installed."
		fi
	else
		if dpkg-query -W -f='${Status}' mysql-server 2>/dev/null | "${GREP:-grep}" -q "install ok installed" \
			|| dpkg-query -W -f='${Status}' mysql-community-server 2>/dev/null | "${GREP:-grep}" -q "install ok installed"; then
			die "MySQL server package is already installed."
		fi
	fi
}

driver_acquire_software() {
	if [ "${MYSQL_VERSION}" != "auto" ]; then
		MAJOR_MINOR="$("${PRINTF:-printf}" '%s' "${MYSQL_VERSION}" | "${AWK:-awk}" -F. '{print $1"."$2}')"
		DISTRO_ID="$(. /etc/os-release && "${PRINTF:-printf}" '%s' "${ID}")"
		DISTRO_CODENAME="$(. /etc/os-release && "${PRINTF:-printf}" '%s' "${VERSION_CODENAME}")"

		PROTO="https://"
		SUB="repo"
		DOM="mysql"
		TLD="com"
		REPO_BASE="${PROTO}${SUB}.${DOM}.${TLD}/apt/${DISTRO_ID}"

		if ! "${WGET:-wget}" -q --spider "${REPO_BASE}/dists/${DISTRO_CODENAME}/Release"; then
			die "Oracle MySQL APT repo does not publish packages for ${DISTRO_ID} ${DISTRO_CODENAME} (use --driver tarball or --driver source)"
		fi

		log "Configuring official Oracle MySQL ${MAJOR_MINOR} APT repository for ${DISTRO_ID} ${DISTRO_CODENAME}"
		"${MKDIR:-mkdir}" -p /etc/apt/keyrings /etc/apt/sources.list.d
		"${WGET:-wget}" -qO- "${PROTO}${SUB}.${DOM}.${TLD}/RPM-GPG-KEY-mysql-2023" \
			| gpg --dearmor --yes -o /etc/apt/keyrings/mysql-keyring.gpg \
			|| die "Failed to download Oracle MySQL GPG signing key"

		case "${MAJOR_MINOR}" in
			8.0) COMP="mysql-8.0" ;;
			8.4) COMP="mysql-8.4-lts" ;;
			*)   COMP="mysql-${MAJOR_MINOR}-innovation" ;;
		esac

		"${CAT:-cat}" > /etc/apt/sources.list.d/mysql.sources <<EOF
X-Repolib-Name: Oracle MySQL
Types: deb
URIs: ${REPO_BASE}
Suites: ${DISTRO_CODENAME}
Components: mysql-apt-config mysql-tools ${COMP}
Signed-By: /etc/apt/keyrings/mysql-keyring.gpg
EOF
	fi
	"${NALA_WRAPPER}" update || die "nala update failed"
}

driver_install_software() {
	if [ "${CLIENT_ONLY}" -eq 1 ]; then
		log "Installing mysql-client via nala"
		if apt-cache show mysql-client >/dev/null 2>&1 \
			&& ! apt-cache policy mysql-client 2>/dev/null | "${GREP:-grep}" -q 'Candidate: (none)'; then
			CLIENT_PKG="mysql-client"
		else
			CLIENT_PKG="default-mysql-client"
		fi
		DEBIAN_FRONTEND=noninteractive "${NALA_WRAPPER}" install --no-install-recommends -y "${CLIENT_PKG}" \
			|| die "Failed to install ${CLIENT_PKG}"
		return 0
	fi

	if ! apt-cache show mysql-server >/dev/null 2>&1 \
		|| apt-cache policy mysql-server 2>/dev/null | "${GREP:-grep}" -q 'Candidate: (none)'; then
		die "No native mysql-server package in this OS repository (Debian ships MariaDB natively; use --driver tarball --version 8.4.4 or --driver source on Debian, or --driver nala on Ubuntu)"
	fi

	log "Installing mysql-server and mysql-client via nala"
	DEBIAN_FRONTEND=noninteractive "${NALA_WRAPPER}" install --no-install-recommends -o DPkg::Options::="--force-unsafe-io" -o DPkg::Options::="--force-confmiss" -y mysql-server mysql-client \
		|| die "Failed to install MySQL packages"

	BASEDIR="/usr"
	MYSQL_BIN="/usr/sbin/mysqld"
}

driver_register_services() {
	"${RM:-rm}" -f "${UNIT}"
}



