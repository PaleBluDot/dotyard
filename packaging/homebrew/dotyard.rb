# Homebrew formula for dotyard, for macOS and for Homebrew on Linux.
#
# This is a template: scripts/build-packages fills in the version and the
# checksum. How to use the result, and why it can't be published yet, is in
# docs/packaging.md.
class Dotyard < Formula
  desc "Install, link and manage the tools in your dotfiles repo"
  homepage "https://github.com/PaleBluDot/dotyard"
  url "https://github.com/PaleBluDot/dotyard/releases/download/v@VERSION@/dotyard-@VERSION@.tar.gz"
  sha256 "@SHA256@"
  # There is no "license" line because dotyard has no license yet.

  # Homebrew's gum is always recent enough, and its yq is the right one
  # (mikefarah's).
  depends_on "gum"
  depends_on "yq"

  # On a Mac, the system's own Bash 3.2 and git are enough. On Linux,
  # Homebrew installs its own.
  uses_from_macos "bash"
  uses_from_macos "git"

  # The program goes in bin/, its data in share/dotyard/. Homebrew adds the
  # README by itself.
  def install
    bin.install "dotyard"
    pkgshare.install "manifests", "hooks"
    man1.install "man/dotyard.1"
    bash_completion.install "completions/dotyard.bash" => "dotyard"
    zsh_completion.install "completions/_dotyard"
    fish_completion.install "completions/dotyard.fish"
  end

  # "brew test dotyard" runs this. --version writes no files. It doesn't show
  # the release's own number yet, so only the name is checked.
  test do
    assert_match "dotyard", shell_output("#{bin}/dotyard --version")
    assert_path_exists pkgshare/"manifests"
    assert_path_exists pkgshare/"hooks"
  end
end
