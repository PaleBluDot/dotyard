# The images the tests run in. tests/run builds one of the targets below:
#
#   debian, fedora, arch   real distros, where real packages are installed.
#                          debian also runs the command-line tests with a
#                          current Bash.
#   bash-3.2               the oldest Bash dotyard supports, the version macOS
#                          has. An Alpine image, so it has no package manager
#                          that dotyard knows; the tests use a fake one.
#
# The distro images have no fixed digest on purpose: Arch only works with its
# newest packages, and the tests should show when a new distro version breaks
# dotyard.

# ─── bats and yq, in fixed versions ─────────────────────────────────────
FROM debian:trixie-slim AS test-tools
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git
COPY install-test-tools /usr/local/bin/
RUN install-test-tools /opt/test-tools

# ─── Debian ─────────────────────────────────────────────────────────────
# zsh and fish are there to test their completions, and openssh-client for dotyard ssh.
FROM debian:trixie-slim AS debian
# tests/run fills in today's date, so Docker's saved copy of the package list
# is at most a day old. An older list names versions that are gone.
ARG PACKAGE_LIST_DATE
RUN echo "package list of $PACKAGE_LIST_DATE" \
  && apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl git sudo zsh fish openssh-client
COPY --from=test-tools /opt/test-tools /opt/test-tools
COPY prepare-test-image /tmp/
RUN /tmp/prepare-test-image
USER tester

# ─── Fedora ─────────────────────────────────────────────────────────────
FROM fedora:latest AS fedora
ARG PACKAGE_LIST_DATE
# util-linux-script has the "script" command, which gives a test a terminal.
RUN echo "package list of $PACKAGE_LIST_DATE" \
  && dnf install -y git sudo util-linux-script
COPY --from=test-tools /opt/test-tools /opt/test-tools
COPY prepare-test-image /tmp/
RUN /tmp/prepare-test-image
USER tester

# ─── Arch ───────────────────────────────────────────────────────────────
FROM archlinux:latest AS arch
ARG PACKAGE_LIST_DATE
# -u as well as -y: Arch doesn't support installing new packages next to old.
RUN echo "package list of $PACKAGE_LIST_DATE" \
  && pacman -Syu --noconfirm git sudo
COPY --from=test-tools /opt/test-tools /opt/test-tools
COPY prepare-test-image /tmp/
RUN /tmp/prepare-test-image
USER tester

# ─── Bash 3.2 ───────────────────────────────────────────────────────────
FROM bash:3.2 AS bash-3.2
# util-linux-misc has the "script" command, which gives a test a terminal. openssh is for
# dotyard ssh.
RUN apk add --no-cache git util-linux-misc openssh
# dotyard doesn't support Alpine. It reads the distro from this file, so this
# makes it act as on Debian, with the fake apt from tests/fake-commands.
RUN printf 'ID=debian\nNAME="Debian, pretended"\n' >/etc/os-release
COPY --from=test-tools /opt/test-tools /opt/test-tools
COPY prepare-test-image /tmp/
RUN /tmp/prepare-test-image
USER tester
