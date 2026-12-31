#!/usr/bin/env bats
#
# What dotyard doctor says about the ssh-agent and about signing with git.

load ../fake-machine

setup() {
  create_fake_machine
  skip_on_macos
  # The project folder can be a worktree that git can't open in the container.
  cd "$FAKE_HOME" || return 1
  # A healthy machine, so that only the ssh-agent can be a problem.
  dotyard link git fd starship
  dotyard doctor fix --force
}

# Makes a pretend command.
# Argument 1: its name. Argument 2: its shell code.
create_fake_command() {
  printf '#!/bin/sh\n%s\n' "$2" >"$FAKE_MACHINE/commands/$1"
  chmod 755 "$FAKE_MACHINE/commands/$1"
}

# Makes systemd know an ssh-agent, as on Debian 13, where openssh-client brings it.
create_fake_systemctl() {
  create_fake_command systemctl '[ "$*" = "--user cat ssh-agent.socket" ]'
}

# Lets dotyard choose how git signs.
include_local_gitconfig() {
  printf '[include]\n\tpath = local.gitconfig\n' >>"$DOTFILES_REPO/config/git/gitconfig"
}

@test "doctor says nothing about the ssh-agent when the repo doesn't sign through dotyard" {
  create_fake_systemctl
  # Exit code 2: there is no agent.
  create_fake_command ssh-add "exit 2"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_not_contains "$output$stderr" "ssh-agent"
}

@test "doctor warns about an ssh-agent that git can't sign with" {
  create_fake_systemctl
  include_local_gitconfig
  # Writes local.gitconfig.
  dotyard doctor fix --force
  create_fake_command ssh-add "exit 2"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$stderr" "[WARN] ssh-agent: not running here, so git can't sign with a key from it"
  # Exit code 1: the agent has no keys.
  create_fake_command ssh-add "exit 1"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$stderr" "[WARN] ssh-agent: on, but it has no keys, so git can't sign with a key from it; add one with: ssh-add"

  # The agent has another key than the one that git signs with.
  create_fake_command ssh-add 'echo "256 SHA256:other me (ED25519)"'
  create_fake_command ssh-keygen 'echo "256 SHA256:signing me (ED25519)"'
  printf '[user]\n\tsigningkey = key::ssh-ed25519 AAAA\n' >>"$DOTFILES_REPO/config/git/gitconfig"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$stderr" "[WARN] ssh-agent: 1 key(s) loaded, but not the one git signs with; add it with: ssh-add <file of the key>"
}

@test "doctor doesn't say that 1Password is needed to sign" {
  include_local_gitconfig
  create_fake_command systemctl "exit 1"
  run --separate-stderr dotyard doctor
  assert_exit_code 0
  assert_contains "$stderr" "dotyard sets nothing up for signing. Signing in another way still works"
}
