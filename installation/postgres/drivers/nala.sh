#!/bin/sh
#: Name:        nala.sh
#: Purpose:     APT/Nala binary package driver for PostgreSQL Server & Client (OS repo + PGDG)
#: Author:      Peter Winter
#: Date:        27/12/2026
#: Version:     1.0
#: Requires:    ca-certificates wget gnupg lsb-release

driver_check_dependencies() {
	NALA_WRAPPER="${NALA_WRAPPER:-${HOME}/installation/nala_wrapper.sh}"
	[ -x "${NALA_WRAPPER}" ] || die "Missing nala_wrapper.sh: ${NALA_WRAPPER}"
}

driver_check_existing() {
	if [ "${CLIENT_ONLY}" -eq 1 ]; then
		if dpkg-query -W -f='${Status}' postgresql-client 2>/dev/null | "${GREP:-grep}" -q "install ok installed"; then
			die "PostgreSQL client package is already installed."
		fi
	else
		if dpkg-query -W -f='${Status}' postgresql 2>/dev/null | "${GREP:-grep}" -q "install ok installed"; then
			die "PostgreSQL server package is already installed."
		fi
	fi
}

driver_acquire_software() {
	if [ "${PG_VERSION}" != "auto" ]; then
		PG_MAJOR="$("${PRINTF:-printf}" '%s' "${PG_VERSION}" | "${AWK:-awk}" -F. '{print $1}')"
		DISTRO_CODENAME="$(. /etc/os-release && "${PRINTF:-printf}" '%s' "${VERSION_CODENAME}")"

		PROTO="https://"
		SUB="apt"
		DOM="postgresql"
		TLD="org"
		REPO_URI="${PROTO}${SUB}.${DOM}.${TLD}/pub/repos/apt"
		KEY_URL="${REPO_URI}/ACCC4CF8.asc"

		if ! "${WGET:-wget}" -q --spider "${REPO_URI}/dists/${DISTRO_CODENAME}-pgdg/Release"; then
			die "PGDG repository does not publish packages for ${DISTRO_CODENAME}-pgdg (use --version auto or --driver source)"
		fi

		log "Configuring official PostgreSQL PGDG repository for ${DISTRO_CODENAME}-pgdg (major: ${PG_MAJOR})"
		"${MKDIR:-mkdir}" -p /etc/apt/keyrings /etc/apt/sources.list.d
		"${WGET:-wget}" -qO- "${KEY_URL}" \
			| gpg --dearmor --yes -o /etc/apt/keyrings/postgresql-keyring.gpg \
			|| die "Failed to download PostgreSQL GPG signing key"

		"${CAT:-cat}" > /etc/apt/sources.list.d/pgdg.sources <<EOF
X-Repolib-Name: PostgreSQL PGDG
Types: deb
URIs: ${REPO_URI}
Suites: ${DISTRO_CODENAME}-pgdg
Components: main
Signed-By: /etc/apt/keyrings/postgresql-keyring.gpg
EOF
	fi
	"${NALA_WRAPPER}" update || die "nala update failed"
}

driver_install_software() {
	if [ "${PG_VERSION}" = "auto" ]; then
		CLIENT_PKG="postgresql-client"
		SERVER_PKG="postgresql"
	else
		PG_MAJOR="$("${PRINTF:-printf}" '%s' "${PG_VERSION}" | "${AWK:-awk}" -F. '{print $1}')"
		CLIENT_PKG="postgresql-client-${PG_MAJOR}"
		SERVER_PKG="postgresql-${PG_MAJOR}"
	fi

	if [ "${CLIENT_ONLY}" -eq 1 ]; then
		log "Installing ${CLIENT_PKG} via nala"
		DEBIAN_FRONTEND=noninteractive "${NALA_WRAPPER}" install --no-install-recommends -y "${CLIENT_PKG}" \
			|| die "Failed to install ${CLIENT_PKG}"
		PSQL_BIN="/usr/bin/psql"
		return 0
	fi

	log "Installing ${SERVER_PKG} and ${CLIENT_PKG} via nala"
	DEBIAN_FRONTEND=noninteractive "${NALA_WRAPPER}" install --no-install-recommends -o DPkg::Options::="--force-unsafe-io" -o DPkg::Options::="--force-confmiss" -y "${SERVER_PKG}" "${CLIENT_PKG}" \
		|| die "Failed to install PostgreSQL packages"

	INSTALLED_MAJOR="$(ls -1 /usr/lib/postgresql 2>/dev/null | sort -n | "${TAIL:-tail}" -n 1)"
	[ -n "${INSTALLED_MAJOR}" ] || die "Unable to detect installed PostgreSQL major version under /usr/lib/postgresql"

	PG_BIN_DIR="/usr/lib/postgresql/${INSTALLED_MAJOR}/bin"
	POSTGRES_BIN="${PG_BIN_DIR}/postgres"
	INITDB_BIN="${PG_BIN_DIR}/initdb"
	PSQL_BIN="/usr/bin/psql"
	DATADIR="/var/lib/postgresql/${INSTALLED_MAJOR}/main"
	CONFIG_DIR="/etc/postgresql/${INSTALLED_MAJOR}/main"
	CONFIG_FILE="${CONFIG_DIR}/postgresql.conf"
	HBA_FILE="${CONFIG_DIR}/pg_hba.conf"
	SERVICE_NAME="postgresql@${INSTALLED_MAJOR}-main"

	"${MKDIR:-mkdir}" -p "${DATADIR}" "${CONFIG_DIR}"
	"${CHOWN:-chown}" -R "${PG_USER}:${PG_GROUP}" "${DATADIR}" "${CONFIG_DIR}"
}

driver_register_services() {
	"${RM:-rm}" -f "${UNIT}"
}

