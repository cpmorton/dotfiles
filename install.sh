#!/bin/sh
# One entry point for every platform this repository supports.
#
#   sh -c "$(curl -fsSL https://raw.githubusercontent.com/cpmorton/dotfiles/main/install.sh)"
#
# What it does depends on where it runs; see "Get started" in README.md.
# POSIX sh on purpose: it has to run before anything else is installed.
set -eu

owner="${DOTFILES_OWNER:-cpmorton}"
ref="${DOTFILES_REF:-main}"
raw="https://raw.githubusercontent.com/${owner}/dotfiles/${ref}"

say() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# Prompts need a terminal. Without one (Codespaces, CI), every chezmoi prompt
# takes its default; .chezmoi.toml.tmpl guarantees there is always one.
chezmoi_flags="--apply"
[ -t 0 ] || chezmoi_flags="${chezmoi_flags} --promptDefaults"

# Run from a checkout (Codespaces runs install.sh from its clone), use that
# checkout as the source; otherwise chezmoi clones github.com/<owner>/dotfiles.
script_dir=""
case "$0" in
install.sh | */install.sh) script_dir="$(cd -P -- "$(dirname -- "$0")" && pwd -P)" ;;
esac

apply_from() { # $1 = chezmoi binary
	if [ -n "${script_dir}" ] && [ -f "${script_dir}/.chezmoi.toml.tmpl" ]; then
		say "Applying dotfiles from ${script_dir}"
		# shellcheck disable=SC2086 # word splitting of the flag list is wanted
		exec "$1" init ${chezmoi_flags} --source="${script_dir}"
	fi
	say "Applying dotfiles from github.com/${owner}/dotfiles (${ref})"
	# shellcheck disable=SC2086
	exec "$1" init ${chezmoi_flags} --branch "${ref}" "${owner}"
}

macos() {
	[ "$(uname -m)" = arm64 ] || die "this setup targets Apple Silicon Macs only"

	# The machine layer (Homebrew and its owner account) is set up once per Mac
	# by an administrator. Every later account only needs its own user layer.
	if [ ! -x /opt/homebrew/bin/brew ] || [ "${DOTFILES_MACHINE:-0}" = 1 ]; then
		if ! id -Gn | tr ' ' '\n' | grep -qx admin; then
			die "Homebrew isn't set up on this Mac yet. Ask an administrator to run this same command first."
		fi
		say "Setting up the machine layer (once per Mac)"
		tmp="$(mktemp -d)"
		trap 'rm -rf "${tmp}"' EXIT
		curl -fsSL "${raw}/macos/machine.sh" -o "${tmp}/machine.sh"
		curl -fsSL "${raw}/macos/Brewfile" -o "${tmp}/Brewfile"
		/bin/bash "${tmp}/machine.sh"
	fi

	eval "$(/opt/homebrew/bin/brew shellenv)"
	command -v chezmoi >/dev/null 2>&1 ||
		die "chezmoi is missing from Homebrew. Ask an administrator to rerun this command with DOTFILES_MACHINE=1."
	apply_from "$(command -v chezmoi)"
}

linux() {
	# daily-driver-os applies this repository itself, at login; see its
	# decision record 0024. Nothing to install by hand there.
	if command -v ujust >/dev/null 2>&1; then
		say "This looks like daily-driver-os. Your dotfiles are applied at login."
		say "To apply them now, run: ujust dotfiles"
		exit 0
	fi

	# Any other Linux, Codespaces included: a per-user chezmoi, no sudo.
	if command -v chezmoi >/dev/null 2>&1; then
		apply_from "$(command -v chezmoi)"
	fi
	bin_dir="${HOME}/.local/bin"
	say "Installing chezmoi into ${bin_dir}"
	# To a file first: a failed download then stops here instead of running nothing.
	installer="$(mktemp)"
	curl -fsSL https://get.chezmoi.io -o "${installer}"
	sh "${installer}" -b "${bin_dir}"
	rm -f "${installer}"
	apply_from "${bin_dir}/chezmoi"
}

case "$(uname -s)" in
Darwin) macos ;;
Linux) linux ;;
*) die "unsupported OS: $(uname -s)" ;;
esac
