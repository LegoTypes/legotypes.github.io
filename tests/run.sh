#!/bin/sh
# Tests for the install page and its script: sh tests/run.sh (from anywhere).
#   - the page pins install/install.sh's sha256, and page and script name one fingerprint;
#   - the script, run under sh with stand-ins for pkg, fetch, opnsense-version, id and
#     register.php, adds the repository, and puts everything back when a step fails.
# sh tests/run.sh --live also checks the copies in other places: the served script, the served
# key's fingerprint, and the command in the LegoTypes/plugins README.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
page=$root/install/index.html
script=$root/install/install.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0 failed=0

eq() { # <name> <expected> <got>
	if [ "$2" = "$3" ]; then
		pass=$((pass + 1))
	else
		failed=$((failed + 1))
		printf 'FAIL: %s\n  expected [%s]\n  got      [%s]\n' "$1" "$2" "$3"
	fi
}
sha() { openssl dgst -sha256 -r "$1" | cut -d' ' -f1; }
hex() { grep -oE '[0-9a-f]{64}' "$1" | sort -u | tr '\n' ' '; }

# --- the page and the script --------------------------------------------------
sum=$(sha "$script")
fp=$(sed -n 's/^FINGERPRINT=//p' "$script")
eq "the script names one fingerprint" 64 "$(printf %s "$fp" | wc -c | tr -d ' ')"
eq "the page's command pins the script's sha256" 1 "$(grep -c "sha256 -c $sum " "$page")"
eq "the page holds the script's sha256 and the fingerprint, and no other" \
	"$(printf '%s\n' "$sum" "$fp" | sort | tr '\n' ' ')" "$(hex "$page")"
eq "the page shows the fingerprint and uses it by hand" 2 "$(grep -c "$fp" "$page")"

# --- the script, against stand-ins --------------------------------------------
B=$T/bin
mkdir -p "$B"
# each stand-in logs its call; $T/db is the repository os-legotypes came from, as pkg query has it;
# FAIL names what fails: a call, the catalogue's signature (untrusted: pkg update still exits 0), a package script once the package is in (script), or the run
# itself, killed while pkg installs, before or after the package is in (killed-*)
cat >"$B/stub" <<'S'
#!/bin/sh
me=${0##*/}
echo "$me $*" >>"$T/log"
case "$me $*" in
"id -u") echo "${ROOT_ID:-0}" ;;
"opnsense-version -a") echo 26.7 ;;
"pkg config ABI") echo FreeBSD:15:amd64 ;;
"pkg query %R os-legotypes") cat "$T/db" 2>/dev/null ;;
"pkg update"*)
	cp "$T/etc/repos/LegoTypes.conf" "$T/seen.conf"
	cp "$T/etc/fingerprints/LegoTypes/trusted/bootstrap" "$T/seen.key"
	[ "${FAIL:-}" != update ] ;;
"pkg rquery -U -r LegoTypes %v os-legotypes") [ "${FAIL:-}" != untrusted ] && echo 1.2_1 ;;
"pkg install"*)
	[ "${FAIL:-}" != install ] || exit 1
	[ "${FAIL:-}" != killed-before ] || { kill -TERM "$PPID"; exit 1; }
	echo LegoTypes >"$T/db"
	echo packaged >"$T/etc/fingerprints/LegoTypes/trusted/legotypes.20260926"
	echo packaged >"$T/etc/repos/LegoTypes.conf"
	[ "${FAIL:-}" != killed-after ] || kill -TERM "$PPID"
	[ "${FAIL:-}" != killed-hard ] || kill -KILL "$PPID"
	[ "${FAIL:-}" != script ] ;;
"register.php "*) [ "${FAIL:-}" != register ] ;;
"fetch "*) [ "${FAIL:-}" != fetch ] ;;
*) echo "unexpected: $me $*" >>"$T/log"; exit 99 ;;
esac
S
chmod +x "$B/stub"
for c in id opnsense-version pkg fetch register.php; do ln -s stub "$B/$c"; done
sed -e "s|^PKGETC=.*|PKGETC=$T/etc|" -e "s|^REGISTER=.*|REGISTER=$B/register.php|" "$script" >"$T/install.sh"
eq "the copy under test reads the test paths" 2 "$(grep -cxF -e "PKGETC=$T/etc" -e "REGISTER=$B/register.php" "$T/install.sh")"

reset() {
	rm -rf "${T:?}/etc" "$T/log" "$T/db" "$T"/seen.* "$T/tmp"
	mkdir -p "$T/etc" "$T/tmp"
	: >"$T/log"
}
run() { # [VAR=value...]: the exit status; output in $T/out
	env PATH="$B:/usr/bin:/bin" TMPDIR="$T/tmp" T="$T" "$@" "${SH:-/bin/sh}" "$T/install.sh" >"$T/out" 2>&1
	echo $?
}
files() { (cd "$T/etc" && find . -type f | sort | tr '\n' ' '); }
leftovers() { find "$T/tmp" -mindepth 1 | wc -l | tr -d ' '; }
installed="./fingerprints/LegoTypes/trusted/legotypes.20260926 ./repos/LegoTypes.conf "

for SH in /bin/sh /bin/dash; do
	[ -x "$SH" ] || continue
	n="$SH:"

	reset
	eq "$n a new install succeeds" 0 "$(run)"
	eq "$n the package's files stay, the bootstrap fingerprint goes" "$installed" "$(files)"
	eq "$n the fingerprint pkg verified with" \
		"$(printf 'function: "sha256"\nfingerprint: "%s"' "$fp")" "$(cat "$T/seen.key")"
	# shellcheck disable=SC2016 # ${ABI} is literal: pkg fills it in
	eq "$n the address pkg read" "$(printf '%s\n' 'LegoTypes: {' \
		"  fingerprints: \"$T/etc/fingerprints/LegoTypes\"," \
		'  url: "https://legotypes.github.io/opnsense-repo/${ABI}/26.7/latest",' \
		'  signature_type: "fingerprints",' '  priority: 5,' '  enabled: yes' '}')" "$(cat "$T/seen.conf")"
	eq "$n the commands that change the firewall, in order" \
		"pkg update -f -r LegoTypes|pkg install -f -y -r LegoTypes os-legotypes|register.php install os-legotypes|" \
		"$(grep -E '^(pkg (update|install)|register)' "$T/log" | tr '\n' '|')"
	eq "$n no temporary file is left" 0 "$(leftovers)"

	for f in update untrusted install killed-before; do
		reset
		eq "$n $f fails: the run fails" 1 "$(run FAIL=$f)"
		eq "$n $f fails: nothing is left behind" "" "$(files)"
		eq "$n $f fails: no fingerprint directory is left" no "$([ -e "$T/etc/fingerprints/LegoTypes" ] && echo yes || echo no)"
		eq "$n $f fails: it is not registered" 0 "$(grep -c '^register' "$T/log")"
		eq "$n $f fails: no temporary file is left" 0 "$(leftovers)"

		reset
		mkdir -p "$T/etc/repos" "$T/etc/fingerprints/LegoTypes/trusted"
		echo mine >"$T/etc/repos/LegoTypes.conf"
		echo mine >"$T/etc/fingerprints/LegoTypes/trusted/other"
		eq "$n $f fails over an older setup: the run fails" 1 "$(run FAIL=$f)"
		eq "$n $f fails over an older setup: its files are back" \
			"./fingerprints/LegoTypes/trusted/other ./repos/LegoTypes.conf mine mine" \
			"$(files)$(cat "$T/etc/repos/LegoTypes.conf" "$T/etc/fingerprints/LegoTypes/trusted/other" | tr '\n' ' ' | sed 's/ $//')"
	done

	reset
	eq "$n a run killed outright while pkg installs fails" 137 "$(run FAIL=killed-hard 2>/dev/null)"
	eq "$n ... and leaves the bootstrap fingerprint" yes "$([ -e "$T/etc/fingerprints/LegoTypes/trusted/bootstrap" ] && echo yes || echo no)"
	eq "$n ... run again, it finishes" 0 "$(run)"
	eq "$n ... and removes it" "$installed" "$(files)"

	# the package is in, and then something fails: it keeps its repository, and a rerun finishes
	for f in register script killed-after; do
		reset
		eq "$n $f, the package in: the run fails" 1 "$(run FAIL=$f)"
		eq "$n $f, the package in: it keeps its repository" "$installed" "$(files)"
		eq "$n $f, the package in: the message says so" "1 0" \
			"$(grep -c 'is installed, but the setup did not finish' "$T/out") $(grep -c 'was not added' "$T/out")"
		eq "$n $f, the package in: no temporary file is left" 0 "$(leftovers)"
		eq "$n $f, the package in: run again, it finishes" 0 "$(run)"
		eq "$n $f, the package in: ... installed again in full, then registered" "register.php install os-legotypes 2" \
			"$(tail -1 "$T/log") $(grep -c '^pkg install' "$T/log")"
	done

	reset
	eq "$n an untrusted catalogue: the message says so" 1 "$(run FAIL=untrusted >/dev/null; grep -c 'not signed with the key' "$T/out")"
	eq "$n ... and nothing is installed from it" 0 "$(grep -c '^pkg install' "$T/log")"

	reset
	mkdir -p "$T/etc/repos"
	echo packaged >"$T/etc/repos/LegoTypes.conf"
	echo unknown-repository >"$T/db"
	eq "$n a copy installed by hand is replaced" 0 "$(run)"
	eq "$n ... from the repository" 1 "$(grep -c '^pkg install -f' "$T/log")"

	reset
	echo LegoTypes >"$T/db"
	eq "$n installed, but its address is gone: installed again" 0 "$(run)"
	eq "$n ... and the address is back" "$installed" "$(files)"

	reset
	eq "$n a series the repository does not serve: the run fails" 1 "$(run FAIL=fetch)"
	eq "$n ... before anything is written" " 0" "$(files) $(grep -cE '^pkg (update|install)' "$T/log")"
	eq "$n not root: the run fails" 1 "$(run ROOT_ID=1000)"
	eq "$n ... before anything is written" "" "$(files)"

	reset
	sed '$d' "$T/install.sh" >"$T/cut.sh"
	env PATH="$B:/usr/bin:/bin" T="$T" "$SH" "$T/cut.sh"
	eq "$n a copy cut off before its last line does nothing" "" "$(cat "$T/log")$(files)"
	eq "$n no call the stand-ins do not know" 0 "$(grep -c '^unexpected' "$T/log")"
done

# --- the copies elsewhere -----------------------------------------------------
if [ "${1:-}" = --live ]; then
	curl -fsSL -o "$T/live.sh" https://legotypes.github.io/install/install.sh
	eq "live: the served script is this one" "$sum" "$(sha "$T/live.sh" 2>/dev/null)"
	curl -fsSL -o "$T/live.pub" https://legotypes.github.io/opnsense-repo/legotypes-pkg-signing.pub
	eq "live: the served key has the script's fingerprint" "$fp" "$(sha "$T/live.pub" 2>/dev/null)"
	curl -fsSL -o "$T/README.md" https://raw.githubusercontent.com/LegoTypes/plugins/main/README.md
	eq "live: the plugins README pins the script's sha256" "$sum " "$(hex "$T/README.md")"
fi

echo "$pass passed, $failed failed"
[ "$failed" -eq 0 ]
