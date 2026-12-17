VERSION="11.8.10"
ARCH="x86_64"

ARCHIVE="mariadb-${VERSION}-linux-systemd-${ARCH}.tar.gz"

URL="https://archive.mariadb.org/mariadb-${VERSION}/bintar-linux-systemd-${ARCH}/${ARCHIVE}"

wget "$URL"

tar xvfz ma*gz -C /opt
