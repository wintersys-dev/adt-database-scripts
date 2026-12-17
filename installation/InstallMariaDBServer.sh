
set -e
if [ -r /home/homedir.dat ]
then
	HOME="$(cat /home/homedir.dat)"
	[ -r "${HOME}/utilities/config/Environment.sh" ] && . "${HOME}/utilities/config/Environment.sh"

	if [ "${1}" = "-h" ] || [ "${1}" = "--help" ]
	then
		"${GREP:-grep}" '^#:' "$0" | "${CUT:-cut}" -c 4-
		exit 0
	fi

fi

${HOME}/installation/InstallNix.sh


nix --extra-experimental-features "nix-command flakes" profile install nixpkgs#mariadb


#"${HOME}/installation/nix_wrapper.sh" --machine-type build-machine install jq shellcheck go
