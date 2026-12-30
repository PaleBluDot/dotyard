# Packaging dotyard

The recipes in `packaging/` turn a release into packages. Nothing here is
published yet, and no script or workflow publishes anything.

| File | For |
|---|---|
| `packaging/homebrew/dotyard.rb` | Homebrew on macOS and Linux |
| `packaging/aur/PKGBUILD` | Arch Linux |
| `packaging/nfpm.yaml` | `.deb` for Debian and Ubuntu, `.rpm` for Fedora |
| `packaging/scoop/dotyard.json` | Scoop on Windows |

They are templates. `scripts/build-packages` replaces `@VERSION@` and
`@SHA256@` with the version and checksum of a release archive.

## Build them

On Linux, with Docker:

```bash
scripts/package --version X.Y.Z
scripts/build-packages dist/dotyard-X.Y.Z.tar.gz
```

The results are in `dist/packages/`. The `.deb` and `.rpm` are finished
packages. The other three are recipes that download the archive from the GitHub
release, so for a real release use the archive from that release:

```bash
gh release download vX.Y.Z --repo PaleBluDot/dotyard --pattern 'dotyard-X.Y.Z.tar.gz' --dir dist
```

The archive must have `manifests/`, `hooks/`, `completions/` and `man/`, or the
script stops.

## Try one

**Debian and Ubuntu**, then **Fedora**:

```bash
sudo apt install ./dist/packages/dotyard_X.Y.Z-1_all.deb
sudo dnf install ./dist/packages/dotyard-X.Y.Z-1.noarch.rpm
```

**Arch Linux.** With the archive next to the `PKGBUILD`, makepkg uses it
instead of downloading:

```bash
cp dist/dotyard-X.Y.Z.tar.gz dist/packages/aur/
cd dist/packages/aur
makepkg --syncdeps --install
```

**Homebrew** only installs from a tap. This makes one on your own machine:

```bash
brew tap-new --no-git local/test
cp dist/packages/homebrew/dotyard.rb "$(brew --repository local/test)/Formula/"
brew trust local/test
brew install local/test/dotyard
```

**Scoop**, in PowerShell:

```powershell
scoop install .\dist\packages\scoop\dotyard.json
```

Homebrew and Scoop always download the archive, so these two don't work while
the repo is private.

## Where the files go

| Package | Program | `manifests/` and `hooks/` |
|---|---|---|
| deb, rpm, Arch | `/usr/bin/dotyard` | `/usr/share/dotyard/` |
| Homebrew | `bin/dotyard` in Homebrew's folder | `share/dotyard/` in Homebrew's folder |
| Scoop | Scoop's folder for dotyard | The same folder |

dotyard finds the two folders next to its own program or in `../share/dotyard`.
From that, and from Homebrew's and Scoop's folder names, it also knows that it
came from a package. `dotyard self-update` then changes nothing and names the
package manager's command, and `dotyard doctor` doesn't link `~/.local/bin/dotyard`.

The apt and dnf commands it names only work once there is a package repo. Until
then, install the newer `.deb` or `.rpm` file the same way as the first one.

The man page and the completions go where each system looks for them. Scoop has
no such place: they stay in dotyard's folder, and Git Bash users can add the
line from `dotyard gen-completions --help` to `~/.bashrc`.

`scripts/build-man-and-completions` writes them from the texts in `src/`, and
`scripts/package` puts them in the archive.

## What dotyard needs

| Package | Required | Optional |
|---|---|---|
| deb | bash, git | gum |
| rpm | bash, git, yq | gum |
| Arch | bash, git, go-yq | gum |
| Homebrew | yq, gum. bash and git on Linux only | |
| Scoop | git (which brings bash), yq | charm-gum |

- **yq on Debian and Ubuntu:** their `yq` package is a different program, so
  the `.deb` doesn't ask for it. After installing, run `dotyard doctor`: it
  downloads the right yq to `~/.local/bin` and checks its checksum. If the
  other yq is already installed, doctor asks you to remove it first.
- **yq on Arch:** `go-yq` is the right one. pacman can't have it and the
  package called `yq` installed together.
- **gum** only makes the setup screens nicer. Without it you get numbered
  lists. apt and dnf install it when the distro has it: Debian 13 and Fedora
  do, Debian 12 and Ubuntu 24.04 don't. pacman and Scoop only mention it.

## What blocks publishing

| Blocker | Blocks |
|---|---|
| **No license.** Nobody else has permission to share dotyard | Everything public: the tap, the AUR, a Scoop bucket and the official repos |
| **The repo is private,** so the download links give a 404 | Homebrew, AUR, Scoop |
| No release with `manifests/` and `hooks/` yet | Everything |
| No tap, AUR or bucket repo | Homebrew, AUR, Scoop |
| No Debian and RPM changelog | The official Debian and Fedora repos |

Once Pavel has chosen a license, add it to the archive and to every recipe:

- `license "…"` in the Homebrew formula
- `license=('…')` in the `PKGBUILD`, and the license file in the package if
  Arch doesn't already ship that license
- `license:` in `nfpm.yaml`, and a `/usr/share/doc/dotyard/copyright` file in
  the `.deb`
- `license` in the Scoop manifest, which says `Unknown` now because Scoop
  requires a value

The AUR also needs a `.SRCINFO` file next to the `PKGBUILD`. Make it with
`makepkg --printsrcinfo >.SRCINFO` each time the `PKGBUILD` changes.
