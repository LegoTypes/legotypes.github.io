#!/bin/sh
# Add the signed LegoTypes package repository to OPNsense: https://legotypes.github.io/install/
#
# What it does, and all it does:
#   1. checks that the repository serves this firewall's OPNsense series and ABI;
#   2. writes the signing key's fingerprint (below) and the repository's address for pkg;
#   3. installs os-legotypes from the repository, which pkg verifies against that fingerprint;
#   4. registers os-legotypes with the firmware, as System > Firmware does for any plugin;
#   5. removes the fingerprint file it wrote: os-legotypes brings its own.
# If os-legotypes does not get installed, the repository's address is put back as it was.
# Running it again is safe: it does the same again, which finishes a run that stopped part way.
#
# The install page pins this file's sha256: change the two together (tests/run.sh checks).
set -eu

# the sha256 of https://legotypes.github.io/opnsense-repo/legotypes-pkg-signing.pub
FINGERPRINT=213c16793ee5bec26098d5be9017e0888af98a94b86e4abddc4e42a78bbe4610
SITE=https://legotypes.github.io/opnsense-repo
PKGETC=/usr/local/etc/pkg
REGISTER=/usr/local/opnsense/scripts/firmware/register.php

CONF=$PKGETC/repos/LegoTypes.conf
KEYS=$PKGETC/fingerprints/LegoTypes
BOOTSTRAP=$KEYS/trusted/bootstrap

die() {
	echo "LegoTypes: $*" >&2
	exit 1
}

# from_repo: os-legotypes is installed, from this repository (so its own fingerprint is too)
from_repo() {
	[ "$(pkg query %R os-legotypes 2>/dev/null)" = LegoTypes ]
}

# finish: on every exit, remove the fingerprint file. After a failure or an interruption, what
# pkg now has installed decides, not how far this script got: with os-legotypes installed the
# address stays; without it the address goes back as it was, since an address without a
# trusted key would fail every later update of this repository
finish() {
	status=$?
	trap - EXIT
	trap '' HUP INT TERM
	set +e
	rm -f "$BOOTSTRAP"
	if [ "$status" -ne 0 ] && from_repo; then
		echo "LegoTypes: os-legotypes is installed, but the setup did not finish: run this script again." >&2
	elif [ "$status" -ne 0 ]; then
		if [ -f "$saved/LegoTypes.conf" ]; then
			cp -p "$saved/LegoTypes.conf" "$CONF"
		else
			rm -f "$CONF"
		fi
		# only if empty: a fingerprint someone else put there stays
		rmdir "$KEYS/trusted" "$KEYS" 2>/dev/null
		echo "LegoTypes: the repository was not added; its address for pkg is as it was before." >&2
	fi
	rm -rf "$saved"
	exit "$status"
}

# everything runs from main, called on the last line, so a cut-off copy does nothing
main() {
	[ "$(id -u)" -eq 0 ] || die "run this as root"
	command -v opnsense-version >/dev/null || die "this is not an OPNsense firewall"
	series=$(opnsense-version -a)
	abi=$(pkg config ABI)
	[ -n "$series" ] && [ -n "$abi" ] || die "cannot read this firewall's OPNsense series and ABI"

	tree=$SITE/$abi/$series/latest
	fetch -qo - "$tree/meta.conf" >/dev/null ||
		die "cannot read $tree: there is no connection to it, or the repository does not serve OPNsense $series on $abi. Nothing was changed."

	umask 022
	saved=$(mktemp -d -t legotypes)
	[ ! -f "$CONF" ] || cp -p "$CONF" "$saved/LegoTypes.conf"
	trap finish EXIT
	trap 'exit 1' HUP INT TERM

	mkdir -p "$KEYS/trusted" "$PKGETC/repos"
	printf 'function: "sha256"\nfingerprint: "%s"\n' "$FINGERPRINT" >"$BOOTSTRAP"
	# ${ABI} stays as it is: pkg fills it in
	cat >"$CONF" <<-EOF
		LegoTypes: {
		  fingerprints: "$KEYS",
		  url: "$SITE/\${ABI}/$series/latest",
		  signature_type: "fingerprints",
		  priority: 5,
		  enabled: yes
		}
	EOF

	# pkg update exits 0 even when no trusted key signed the catalogue; only a verified one can be read
	if ! pkg update -f -r LegoTypes || [ -z "$(pkg rquery -U -r LegoTypes %v os-legotypes 2>/dev/null)" ]; then
		die "the repository's catalogue could not be read, or is not signed with the key this script trusts"
	fi
	# -f: installed again even at the same version, so a copy added by hand is replaced by the
	# repository's, and the package's own install steps run in full after an interrupted run
	pkg install -f -y -r LegoTypes os-legotypes || die "os-legotypes could not be installed"
	"$REGISTER" install os-legotypes || die "os-legotypes could not be registered with the firmware"

	echo
	echo "LegoTypes: the repository is added. Install plugins in System > Firmware > Plugins."
}

main
