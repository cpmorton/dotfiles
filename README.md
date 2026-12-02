# dotfiles

My personal settings, one repository for every machine I use: the daily-driver
Linux image, Macs, and any other Linux box or Codespace. Applied with
[chezmoi](https://www.chezmoi.io/).

**This repository is public.** No secrets, tokens or keys, ever.

## Get started

One line, on any of them:

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/cpmorton/dotfiles/main/install.sh)"
```

[`install.sh`](install.sh) works out where it is and does the right thing:

| Where you run it | What happens | You need |
| --- | --- | --- |
| A Mac with nothing set up yet | Sets up the Mac for everyone (Homebrew and the shared tools, once), then your own account | An administrator account |
| A Mac someone already set up | Sets up your own account only: no admin, nothing outside your home | Any account |
| [`daily-driver-os`](https://github.com/cpmorton/daily-driver-os) | Nothing to install: the image applies these dotfiles at login. Tells you to run `ujust dotfiles` to apply now | Nothing |
| Any other Linux, or a Codespace | Installs chezmoi in `~/.local/bin` and applies your settings: git, the GitHub sign-in, and the zsh and Neovim setup for when those are installed | Nothing |

It asks for your name and email for git, once. With no terminal (Codespaces,
CI, the image at login) it takes the defaults: your account's full name and
GitHub's no-reply address.

Rather not pipe curl into a shell? Clone and run the same script:

```sh
git clone https://github.com/cpmorton/dotfiles && sh dotfiles/install.sh
```

Codespaces does this for you when this repository is set as your dotfiles
repository in GitHub's Codespaces settings.

After that, `chezmoi update` pulls and applies the latest, and `chezmoi diff`
shows what an apply would change before it does.

## On a Mac

Apple Silicon only. A Mac is set up in two layers, so it can have several
accounts that share tools but not settings.

**The machine layer** ([`macos/machine.sh`](macos/machine.sh)), run once per
Mac by an administrator. Each step says what it will do and asks first:

1. Xcode Command Line Tools.
2. `brewadmin`: a hidden standard account that owns Homebrew. No password, no
   login, no admin rights. This is Homebrew's own
   [dedicated managing account](https://docs.brew.sh/Homebrew-for-Mac-Admins)
   pattern: every account runs the same tools, and no one person's account
   owns what everyone runs.
3. Homebrew at `/opt/homebrew`, owned by `brewadmin`.
4. `/etc/homebrew/brew.env`: no analytics, and apps go to
   `/Applications/Homebrew`.
5. Touch ID for `sudo`.
6. Everything in [`macos/Brewfile`](macos/Brewfile).
7. The firewall on. FileVault is reported, not changed: where its recovery
   key goes is a policy decision.

Rerun it any time with `DOTFILES_MACHINE=1` in front of the one-liner, or
`bash macos/machine.sh --dry-run` from a clone to see what it would do.
Administrators install and upgrade with plain `brew`: the shell routes those
commands through `brew as-brew-user` for them.

**The user layer**, run by each account, the first administrator included.
Everything lands in that account's home:

- **Shell:** zsh with [antidote](https://antidote.sh/) plugins, the
  [Starship](https://starship.rs/) prompt, fzf, and `~/.zshrc.local` for
  anything that's only yours.
- **Terminal:** Ghostty, with JetBrains Mono Nerd Font in your own
  `~/Library/Fonts`.
- **Languages:** Python, uv and Node through [mise](https://mise.jdx.dev/),
  per account. A project pins its own versions in its `mise.toml`.
- **Editors:** [LazyVim](https://www.lazyvim.org/), with plugins locked to
  `dot_config/nvim/lazy-lock.json` so every account gets the same editor. VS
  Code with Neovim as its editor and four extensions; projects bring their own
  extensions through `devcontainer.json`.
- **AI:** Claude Code (Anthropic's installer, per account, updates itself),
  and an Ollama server for your account at login.
- **Containers:** Docker on [Colima](https://github.com/abiosoft/colima), one
  VM per account.
- **macOS:** a few Finder, Dock, keyboard and screenshot preferences, listed in
  `.chezmoiscripts/run_onchange_after_40-darwin-defaults.sh.tmpl`.

### Adding someone to the Mac

1. An administrator creates their account in System Settings, Users & Groups.
   A standard account is enough.
2. They log in and run the one-liner. That's all.

### After the first run

**Your SSH key (Secretive).** Open Secretive from Applications/Homebrew, create
a key, and require authentication for it. The private half stays in the Secure
Enclave and every use asks for Touch ID, so nothing running as you, an agent
included, can use it without you. Then:

1. Add the public key to GitHub twice: as an authentication key and as a
   signing key.
2. Run `chezmoi edit-config` and paste it as `signing_key`.
3. Run `chezmoi apply`. Your commits and tags are signed from then on.

**Docker.** Start your VM once; Colima remembers the settings:

```sh
colima start --vm-type vz --cpus 4 --memory 8
```

**Ollama.** Only one account at a time can serve on port 11434. In a second
account that's logged in at the same time, run `ollama serve` by hand, or set
`ollama = false` with `chezmoi edit-config` and run `chezmoi apply`.

### Worth knowing

- **GitHub's token works without Touch ID.** `gh auth login` keeps a token in
  your Keychain, and git over HTTPS uses it, so anything running as you can
  too. Give agents their own macOS account and their own tokens, not yours.
- **Apps don't update themselves.** `brewadmin` owns them, so VS Code and
  Ghostty updates come from an administrator's `brew upgrade`.
- **VS Code's settings are a link into this repository.** Change a setting in
  VS Code and it shows up in `chezmoi git status`, ready to commit.

## On daily-driver-os

The image has the tools (zsh, Neovim, Starship, mise, fzf, ripgrep, fd and
lazygit; its decision record 0026), and this repository brings their settings:
the same shell and editor as on a Mac. Its decision record 0004 ("Where software
and configuration go") is the rule for what belongs here.

New users log in to zsh. An account made before that keeps bash until it
switches:

    homectl update "$USER" --shell=/usr/bin/zsh

Nothing to run, usually. When localadmin names this repository for a user (in
the machine defaults, at first boot, or with `ujust homed-user`), the image
applies it at that user's first login and updates it at every login and daily;
see its decision record 0024. By hand, only when a notification asks, or in a
home nobody named a repository for:

    ujust dotfiles [<github-user>]

Applied with nobody at the keyboard, so **every prompt needs a default**
(`promptStringOnce . "key" "question" "default"`), and scripts that need a
terminal check for one and skip without it.

What's tied to Mac apps (Ghostty, Secretive, Homebrew's docker plugins, the
Mac setup scripts) is ignored on Linux; see `.chezmoiignore`. CI applies this
repository on both and checks which files land.

## What's here, and where it came from

| File | Becomes | Why |
| --- | --- | --- |
| `install.sh` | nothing on disk | The one entry point. POSIX sh, so it runs before anything is installed |
| `.chezmoi.toml.tmpl` | `~/.config/chezmoi/chezmoi.toml` | Name and email, once per machine: unattended, your account's full name and GitHub's no-reply address. Holds the `secrets` switch, and on a Mac `signing_key` and `ollama` |
| `dot_gitconfig.tmpl` | `~/.gitconfig` | Your name and email are personal. On Linux, git's defaults and the gh credential helper are in the image's `/etc/gitconfig`; a Mac has no image, so they're here too, with commit signing |
| `run_after_20-github-auth.sh` | nothing on disk | `gh auth login` stores a token in your keyring: a secret, per user. Runs on every apply, so the sign-in waits for one with a terminal |
| `macos/machine.sh`, `macos/Brewfile` | nothing in your home | The Mac's machine layer, above |
| `macos/vscode/` | `~/Library/Application Support/Code/User/settings.json` (a link) and extensions | VS Code kept light: devcontainers carry each project's extensions |
| `dot_zprofile`, `dot_zshrc`, `dot_zsh_plugins.txt` | `~/.zprofile`, `~/.zshrc`, `~/.zsh_plugins.txt` | zsh, the same on every OS |
| `dot_config/` | `~/.config/` (starship, mise, nvim everywhere; ghostty and git signing on a Mac) | Tool settings |
| `private_dot_ssh/private_config` | `~/.ssh/config` | Points SSH at Secretive's agent. Your own hosts go in `~/.ssh/config.d/` |
| `dot_docker/create_config.json` | `~/.docker/config.json`, once | Lets the docker CLI find Homebrew's compose and buildx plugins. Created once, then Docker owns it |
| `.chezmoiscripts/` | nothing on disk | Setup steps. Everywhere: mise's language versions and LazyVim's plugins. On a Mac (`*-darwin-*`): Claude Code, VS Code, macOS preferences, Ollama. Each reruns only when what it installs changes |
| `.chezmoiexternal.toml.tmpl` | `~/.local/share/antidote/`, and the font in `~/Library/Fonts` or `~/.local/share/fonts` | antidote and the font, each pinned by checksum |

## Moved out of this repository

- VS Code's `settings.json` for podman on Linux: replaced by the image's
  `podman-docker`, `docker-compose` link and `DOCKER_HOST`, which work for
  every account with no settings.
- Git `init.defaultBranch`, `pull.rebase` and the gh credential helper on
  Linux: now in the image's `/etc/gitconfig`.

Secret values will come from a password manager through templates; `secrets`
in `.chezmoi.toml.tmpl` is where that gets switched on.
