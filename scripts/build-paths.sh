# shellcheck shell=bash
# Copied from ReleaseKit (kellyredding/ReleaseKit) at commit
# 87072b8a4e655f8cd6a71e50890e0424740304c9: these functions of its
# scripts/artifacts.sh, unchanged. Mend one there, then copy it again.

# Whether FILE is Mach-O, thin or universal, by its first four bytes in the
# file's order, the six update-forward.sh's rk_update_forward_runnable takes
# (which says why): thin cffaedfe, cefaedfe, feedfacf and feedface; universal
# cafebabe and cafebabf, always big-endian on disk. Read in bash, with no
# process: in the C locale -n counts bytes, and -d '' stops at a NUL, which
# bash 5 would otherwise drop, so a short file or one with a NUL in its first
# four bytes never matches, as with od.
rk_is_macho() {
  local LC_ALL=C magic=
  [[ -f "$1" && ! -L "$1" ]] || return 1
  IFS= read -r -n 4 -d '' magic 2>/dev/null <"$1" || true
  case "$magic" in
    $'\xcf\xfa\xed\xfe'|$'\xce\xfa\xed\xfe'|$'\xfe\xed\xfa\xcf'|$'\xfe\xed\xfa\xce') return 0 ;;
    $'\xca\xfe\xba\xbe'|$'\xca\xfe\xba\xbf') return 0 ;;
  esac
  return 1
}

# Every Mach-O file inside BUNDLE, its main executable too, one a line.
rk_bundle_macho() {
  local path
  [[ -d "$1/Contents" ]] || return 0
  while IFS= read -r -d '' path; do
    if rk_is_macho "$path"; then printf '%s\n' "$path"; fi
  done < <(find "$1/Contents" -type f -print0)
}

# This account's home folder, from the password database and never from HOME,
# which a test sandboxes, or nothing. git-credentials.sh says why only such a name
# is expanded, and what RK_REAL_HOME is. Usage: rk_account_home
rk_account_home() {
  local name home="${RK_REAL_HOME:-}"
  if [[ -z "$home" ]]; then
    name="$(id -un 2>/dev/null)" || name=
    case "$name" in
      '' | -* | *[!A-Za-z0-9._-]*) ;;
      *[!0-9]*) eval "home=~$name" ;;
    esac
  fi
  if [[ "$home" == /* && -d "$home" ]]; then printf '%s\n' "$home"; fi
}

# Takes the app's root and this account's home out of ARTIFACT's programs, before
# they are signed: the linker's debug entries whole, and a path a compiler wrote in
# at its own length, or all after it would move. Usage: rk_remove_build_paths ARTIFACT
rk_remove_build_paths() {
  local file from said home folders
  home="$(rk_account_home)"
  # Each as it is named and as it is on disk.
  folders="$(for folder in "${RK_ROOT:-}" "$home" "${HOME:-}"; do
    [[ "$folder" == /?*/?* && -d "$folder" ]] || continue
    printf '%s\n' "${folder%/}"
    (cd -P "$folder" && pwd -P)
  done)"
  while IFS= read -r file; do
    from="$file"
    # MEASURED (Xcode 27.3): strip changes a file with no such entry too, and
    # refuses to write over a read-only one, which a library often is.
    if rk_is_macho "$file" \
       && ! xcrun nm -ap -arch all "$file" </dev/null 2>/dev/null | awk '$2 == "-" && $5 ~ /^O?SOL?$/ { n = 1 } END { exit n }'; then
      from="$file.stripped"
      said="$(xcrun strip -S -o "$from" "$file" </dev/null 2>&1)" \
        || rk_die "${file##*/}'s debug entries, which name the folders it was built in, couldn't be removed:"$'\n'"$said"
    fi
    LC_ALL=C RK_BUILD_FOLDERS="$folders" /usr/bin/perl -e '
      use strict;
      my ($file, $from) = @ARGV;
      # The longest first: the root is usually in the home folder.
      my @folders = sort { length $b <=> length $a } split /\n/, $ENV{RK_BUILD_FOLDERS};
      my $any = join "|", map { quotemeta } @folders;
      open my $in, "<:raw", $from or exit 1;
      my $data = do { local $/; <$in> } // "";
      my $found = @folders && $data =~ s{($any)(?![A-Za-z0-9._-])}{"/" . "_" x (length($1) - 1)}ge;
      exit 0 unless $found || $from ne $file;
      my $mode = (stat $file)[2] & 07777;
      open my $out, ">:raw", "$file.clean" or exit 1;
      print $out $data or exit 1;
      close $out or exit 1;
      chmod $mode, "$file.clean" and rename "$file.clean", $file or exit 1;' "$file" "$from" </dev/null 2>/dev/null \
      || rk_die "the folders ${file##*/} was built in couldn't be taken out of it"
    [[ "$from" == "$file" ]] || rm -f "${from:?}"
  done < <(if [[ -d "$1" ]]; then rk_bundle_macho "$1"; else printf '%s\n' "$1"; fi)
}
