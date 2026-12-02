#!/bin/bash
# The machine layer for a Mac: run once per Mac by an administrator, then any
# time to bring it back in line. Safe to rerun; every step checks first.
#
#   bash macos/machine.sh [--dry-run] [--yes]
#
# What it does, in order (each step asks first unless --yes):
#   1. Xcode Command Line Tools (git, compilers)
#   2. A hidden standard account that owns Homebrew (no password, no login)
#   3. Homebrew at /opt/homebrew, owned by that account
#   4. /etc/homebrew/brew.env: no analytics, casks into a folder it owns
#   5. Touch ID for sudo (/etc/pam.d/sudo_local)
#   6. The machine Brewfile, installed as the owner account
#   7. Firewall on; FileVault status reported, not changed
#
# The pattern is Homebrew's own "dedicated managing account":
# https://docs.brew.sh/Homebrew-for-Mac-Admins
set -euo pipefail

BREW_OWNER="${BREW_OWNER:-brewadmin}"
BREW_PREFIX=/opt/homebrew
# Casks go here instead of /Applications, which the owner can't write to.
# Apps in a subfolder of /Applications still show up in Launchpad and Spotlight.
APPDIR=/Applications/Homebrew
here="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
BREWFILE="${BREWFILE:-${here}/Brewfile}"

dry_run=0
assume_yes=0
for arg in "$@"; do
	case "${arg}" in
	--dry-run) dry_run=1 ;;
	--yes | -y) assume_yes=1 ;;
	-h | --help)
		sed -n '2,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "unknown option: ${arg}" >&2
		exit 2
		;;
	esac
done

say() { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}
# Print, then run, unless this is a dry run.
run() {
	printf '    $ %s\n' "$*"
	[[ ${dry_run} == 1 ]] || "$@"
}
confirm() {
	[[ ${assume_yes} == 1 || ${dry_run} == 1 ]] && return 0
	local answer
	read -r -p "    $1 [Y/n] " answer </dev/tty
	[[ -z ${answer} || ${answer} == [Yy]* ]]
}

preflight() {
	[[ "$(uname -s)" == Darwin ]] || die "macOS only"
	[[ "$(uname -m)" == arm64 ]] || die "Apple Silicon only (Homebrew on Intel is Tier 3)"
	[[ ${EUID} -ne 0 ]] || die "run as an administrator, not as root; it asks for sudo when needed"
	id -Gn | tr ' ' '\n' | grep -qx admin || die "$(id -un) is not an administrator"
	[[ -f ${BREWFILE} ]] || die "no Brewfile at ${BREWFILE}"
	if [[ ${dry_run} == 0 ]]; then
		say "This sets up the machine layer for every account on this Mac."
		note "It needs sudo; macOS asks for your password (or Touch ID, once step 5 is done)."
		sudo -v
	fi
}

step_clt() {
	say "1. Xcode Command Line Tools"
	if xcode-select -p >/dev/null 2>&1 && xcrun --find git >/dev/null 2>&1; then
		note "already installed at $(xcode-select -p)"
		return
	fi
	confirm "Install the Command Line Tools?" || die "Homebrew needs them for git"
	run xcode-select --install || true
	[[ ${dry_run} == 1 ]] && return
	note "Finish the installer dialog that just opened."
	until xcrun --find git >/dev/null 2>&1; do sleep 10; done
	note "installed"
}

step_owner() {
	say "2. Homebrew owner account (${BREW_OWNER})"
	if id "${BREW_OWNER}" >/dev/null 2>&1; then
		note "exists: $(id "${BREW_OWNER}")"
		return
	fi
	note "A hidden standard account: no admin rights, no password, nobody logs in as it."
	note "Administrators reach it through sudo; that's how 'brew as-brew-user' works."
	confirm "Create ${BREW_OWNER}?" || die "the owner account is required"
	# A free UID below 500: macOS hides those from the login window by default.
	local uid=450
	while dscl . -search /Users UniqueID "${uid}" 2>/dev/null | grep -q .; do
		uid=$((uid + 1))
		((uid < 500)) || die "no free UID between 450 and 499"
	done
	local u="/Users/${BREW_OWNER}"
	run sudo dscl . -create "${u}"
	run sudo dscl . -create "${u}" RealName "Homebrew Management"
	run sudo dscl . -create "${u}" UniqueID "${uid}"
	# staff as the primary group: Homebrew then strips group and other write
	# from the prefix, so no other account can change what everyone runs.
	run sudo dscl . -create "${u}" PrimaryGroupID 20
	run sudo dscl . -create "${u}" UserShell /bin/zsh
	run sudo dscl . -create "${u}" NFSHomeDirectory "${u}"
	# "*" is a disabled password: no login window, no ssh, no su.
	run sudo dscl . -create "${u}" Password '*'
	run sudo dscl . -create "${u}" IsHidden 1
	run sudo /usr/bin/install -d -o "${BREW_OWNER}" -g staff -m 0750 "${u}"
}

step_homebrew() {
	say "3. Homebrew at ${BREW_PREFIX}"
	if [[ -x ${BREW_PREFIX}/bin/brew ]]; then
		local current
		current="$(stat -f %Su "${BREW_PREFIX}")"
		note "installed, owned by ${current}"
		[[ ${current} == "${BREW_OWNER}" ]] ||
			note "warning: owned by ${current}, not ${BREW_OWNER}. Not changing an existing install; see README."
		return
	fi
	confirm "Install Homebrew as ${BREW_OWNER}?" || die "Homebrew is required"
	# Homebrew's documented shell-installer path for a non-admin owner: root
	# provisions the prefix, the owner runs the installer, nobody else writes it.
	local tmp
	tmp="$(mktemp -d)"
	run curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "${tmp}/install.sh"
	run sudo /usr/bin/install -d -o root -g wheel -m 0755 /opt
	run sudo /usr/bin/install -d -o "${BREW_OWNER}" -g staff -m 0755 "${BREW_PREFIX}"
	printf '    $ sudo -i -u %s env NONINTERACTIVE=1 bash -s < install.sh\n' "${BREW_OWNER}"
	if [[ ${dry_run} == 0 ]]; then
		# shellcheck disable=SC2024 # our shell reads the file; the owner's bash gets it on stdin
		sudo -i -u "${BREW_OWNER}" /usr/bin/env NONINTERACTIVE=1 /bin/bash -s -- <"${tmp}/install.sh"
	fi
	rm -rf "${tmp}"
}

step_brew_env() {
	say "4. /etc/homebrew/brew.env"
	local want
	want="$(
		cat <<EOF
HOMEBREW_NO_ANALYTICS=1
HOMEBREW_CASK_OPTS=--appdir=${APPDIR}
EOF
	)"
	if [[ -f /etc/homebrew/brew.env ]] && [[ "$(cat /etc/homebrew/brew.env)" == "${want}" ]]; then
		note "up to date"
	elif confirm "Write brew.env (no analytics; casks into ${APPDIR})?"; then
		local tmp
		tmp="$(mktemp)"
		printf '%s\n' "${want}" >"${tmp}"
		run sudo /usr/bin/install -d -o root -g wheel -m 0755 /etc/homebrew
		run sudo /usr/bin/install -o root -g wheel -m 0644 "${tmp}" /etc/homebrew/brew.env
		rm -f "${tmp}"
	fi
	if [[ ! -d ${APPDIR} ]]; then
		run sudo /usr/bin/install -d -o "${BREW_OWNER}" -g admin -m 0755 "${APPDIR}"
	fi
}

step_touch_id() {
	say "5. Touch ID for sudo"
	local f=/etc/pam.d/sudo_local
	if [[ -f ${f} ]] && grep -Eq '^auth[[:space:]]+sufficient[[:space:]]+pam_tid\.so' "${f}"; then
		note "already on"
		return
	fi
	[[ -f ${f}.template ]] || {
		note "no ${f}.template on this macOS; skipping"
		return
	}
	[[ -f ${f} ]] && {
		note "${f} exists with other content; leaving it alone"
		return
	}
	confirm "Turn on Touch ID for sudo (all admins on this Mac)?" || return 0
	local tmp
	tmp="$(mktemp)"
	# Uncomment only the pam_tid line Apple ships commented out. sudo_local
	# survives macOS updates, unlike edits to /etc/pam.d/sudo itself.
	sed -E 's/^#[[:space:]]*(auth[[:space:]]+sufficient[[:space:]]+pam_tid\.so)/\1/' "${f}.template" >"${tmp}"
	grep -Eq '^auth[[:space:]]+sufficient[[:space:]]+pam_tid\.so' "${tmp}" ||
		die "unexpected ${f}.template format; not writing ${f}"
	run sudo /usr/bin/install -o root -g wheel -m 0444 "${tmp}" "${f}"
	rm -f "${tmp}"
}

step_bundle() {
	say "6. Machine Brewfile"
	# as-brew-user keeps the caller's working directory, and the owner can't read
	# an admin's home, so stage the Brewfile somewhere it can.
	local tmp
	tmp="$(mktemp -d)"
	chmod 0755 "${tmp}"
	install -m 0644 "${BREWFILE}" "${tmp}/Brewfile"
	if (cd "${tmp}" && "${BREW_PREFIX}/bin/brew" as-brew-user bundle check --file="${tmp}/Brewfile") >/dev/null 2>&1; then
		note "everything in the Brewfile is installed"
	elif confirm "Install the Brewfile as ${BREW_OWNER}?"; then
		(cd "${tmp}" && run "${BREW_PREFIX}/bin/brew" as-brew-user bundle install --file="${tmp}/Brewfile")
	fi
	rm -rf "${tmp}"
}

step_security() {
	say "7. Firewall and FileVault"
	local fw=/usr/libexec/ApplicationFirewall/socketfilterfw
	if "${fw}" --getglobalstate 2>/dev/null | grep -qi 'enabled'; then
		note "firewall: on"
	elif confirm "Turn the firewall on?"; then
		run sudo "${fw}" --setglobalstate on || note "could not change it; an MDM profile may manage the firewall"
	fi
	# FileVault is left to you (or Volantis's MDM): turning it on means a
	# recovery key, and where that key goes is a policy decision.
	note "FileVault: $(fdesetup status 2>/dev/null | head -1)"
	note "Owner account secure token: $(sysadminctl -secureTokenStatus "${BREW_OWNER}" 2>&1 | sed 's/.*Secure token is //')"
}

preflight
step_clt
step_owner
step_homebrew
step_brew_env
step_touch_id
step_bundle
step_security

say "Machine layer done."
note "Each account (yours included) now runs its own user layer:"
# shellcheck disable=SC2016 # printed for the reader, not expanded
note '  sh -c "$(curl -fsSL https://raw.githubusercontent.com/cpmorton/dotfiles/main/install.sh)"'
