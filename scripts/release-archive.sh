# shellcheck shell=bash
# How bin/release and bin/release-add keep the account and folders of the
# machine that builds a download out of it. Sourced from the checkout's root.

# shellcheck source=SCRIPTDIR/build-paths.sh
. scripts/build-paths.sh

rk_die() { echo "Error: $*" >&2; exit 1; }

# Usage: clean_program PROGRAM
clean_program() {
  RK_ROOT="$(pwd)"
  rk_remove_build_paths "$1"
  # Apple Silicon kills a program that no longer matches its signature. Ad hoc,
  # as the linker's own is.
  rk_is_macho "$1" || return 0
  codesign --force --sign - --identifier claude-persona "$1" 2>/dev/null \
    || rk_die "${1##*/} couldn't be signed after the folders it was built in were taken out."
  codesign --verify --strict "$1" 2>/dev/null || rk_die "${1##*/}'s signature doesn't verify."
}

# Usage: pack_archive ARCHIVE FILE: FILE alone, with root as its owner.
pack_archive() {
  local tar=tar options=(--owner=root:0 --group=wheel:0)
  # On a Mac, the system's own: another on PATH may be GNU's.
  [ "$(uname -s)" != Darwin ] || tar=/usr/bin/tar
  case "$("$tar" --version)" in
    bsdtar*) options=(--uid 0 --gid 0 --uname root --gname wheel --no-xattrs --no-fflags) ;;
  esac
  COPYFILE_DISABLE=1 "$tar" "${options[@]}" -czf "$1" -C "$(dirname "$2")" "$(basename "$2")"
}

# The core offers a variable too when there's no list, but never heeds one for
# an archive.
# shellcheck disable=SC2088 # shown, not opened
list_is_read="The list is read from ~/.config/claude-persona/denylist.txt alone, whatever a variable names."

# Usage: check_archive ARCHIVE
check_archive() {
  bin/check-archive "$1" >&2 \
    || rk_die "the check of the archive for private details didn't pass, so this run published nothing. Put right what it says above, then run it again. $list_is_read"
}

# The same check on an archive of VERSION.txt alone: a machine it can't run on
# is refused before the slow build.
try_archive_check() {
  local trial said
  trial="$(mktemp -d)"
  pack_archive "$trial/trial.tar.gz" VERSION.txt
  if ! said="$(bin/check-archive "$trial/trial.tar.gz" 2>&1)"; then
    rm -rf "${trial:?}"
    printf '%s\n' "$said" >&2
    rk_die "the check for private details can't be made here, so nothing was built. Put right what it says above, then run it again. $list_is_read"
  fi
  rm -rf "${trial:?}"
}
