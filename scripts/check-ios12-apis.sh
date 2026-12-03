#!/usr/bin/env bash
set -euo pipefail

# Report iOS 13+ APIs in Swift files. Lazarus targets iOS 12.0.
# Comments and string literals are ignored. Compatible with macOS bash 3.2.
#
# Usage:
#   ./scripts/check-ios12-apis.sh FILE.swift [...]   scan these files
#   ./scripts/check-ios12-apis.sh                     scan .swift paths found in hook JSON on stdin,
#                                                     else every Swift file under ios/
# Exit 0 when clean. Exit 1 when violations are found (path:line:col on stderr).

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$ROOT"

FILES=()

add_candidate() {
  local p="$1"
  [[ "$p" == *.swift ]] || return 0
  p="${p#"$ROOT"/}"
  if [[ -f "$p" ]]; then
    FILES+=("$p")
  elif [[ "$p" == */ios/* && -f "ios/${p#*/ios/}" ]]; then
    FILES+=("ios/${p#*/ios/}")
  fi
}

for arg in "$@"; do
  add_candidate "$arg"   # an unexpanded "{{filePath}}" is skipped here
done

if [[ ${#FILES[@]} -eq 0 && ! -t 0 ]]; then
  while IFS= read -r p; do
    add_candidate "$p"
  done < <(perl -0777 -ne 'while (/"((?:[^"\\]|\\.)*?\.swift)"/g) { my $s = $1; $s =~ s{\\/}{/}g; print "$s\n" }')
fi

if [[ ${#FILES[@]} -eq 0 && -d ios ]]; then
  while IFS= read -r f; do
    FILES+=("$f")
  done < <(find ios -type f -name '*.swift' -not -path '*/build/*' -not -path '*/DerivedData/*' -not -path '*/.build/*' -not -path '*/.swiftpm/*' | LC_ALL=C sort)
fi

if [[ ${#FILES[@]} -eq 0 ]]; then
  echo "ios12-api-scan: no Swift files to scan"
  exit 0
fi

perl - "${FILES[@]}" <<'PERL'
use strict;
use warnings;

my @rules = (
  ['SwiftUI',                  qr/\bSwiftUI\b/],
  ['Combine',                  qr/\bCombine\b/],
  ['async',                    qr/(?<!\.)\basync\b(?!\s*:)/],   # allows DispatchQueue.main.async
  ['await',                    qr/(?<!\.)\bawait\b(?!\s*:)/],
  ['Task {',                   qr/\bTask\s*\{/],
  ['actor',                    qr/(?<!\.)\bactor\s+(?=[A-Za-z_])/],   # allows `let actor = ...`
  ['SceneDelegate',            qr/SceneDelegate/],
  ['UIScene',                  qr/UIScene/],
  ['UIImage(systemName:',      qr/UIImage\(\s*systemName\s*:/],
  ['UIColor.systemBackground', qr/UIColor\.systemBackground\b/],
  ['UIColor.label',            qr/UIColor\.label\b/],             # not option.label
  ['PHPicker',                 qr/PHPicker/],
  ['VisionKit',                qr/VisionKit/],
  ['VNRecognizeTextRequest',   qr/VNRecognizeTextRequest/],
  ['DiffableDataSource',       qr/DiffableDataSource/],
  ['CompositionalLayout',      qr/CompositionalLayout/],
  ['UIMenu',                   qr/\bUIMenu\b/],                   # allows UIMenuController
  ['URLSession.bytes',         qr/URLSession\.bytes\b|\.bytes\(\s*(?:from|for)\s*:/],
  ['webSocketTask',            qr/webSocketTask/],
);

my $depth = 0;   # nested /* */ comment depth, carried across lines

# Blank out comments and string literals, keeping column positions.
sub code_only {
  my ($s) = @_;
  my ($out, $i, $n, $in_str) = ('', 0, length($s), 0);
  while ($i < $n) {
    my $c   = substr($s, $i, 1);
    my $two = substr($s, $i, 2);
    if ($depth > 0) {
      if    ($two eq '/*') { $depth++; $out .= '  '; $i += 2 }
      elsif ($two eq '*/') { $depth--; $out .= '  '; $i += 2 }
      else                 { $out .= ' '; $i++ }
    } elsif ($in_str) {
      if    ($c eq '\\') { $out .= '  '; $i += 2 }
      elsif ($c eq '"')  { $in_str = 0; $out .= ' '; $i++ }
      else               { $out .= ' '; $i++ }
    } elsif ($two eq '//') {
      last;
    } elsif ($two eq '/*') {
      $depth++; $out .= '  '; $i += 2;
    } elsif ($c eq '"') {
      $in_str = 1; $out .= ' '; $i++;
    } else {
      $out .= $c; $i++;
    }
  }
  return $out;
}

my ($count, %bad_files, %seen) = (0);
for my $file (@ARGV) {
  next if $seen{$file}++;
  open(my $fh, '<', $file) or do { print STDERR "$file: cannot read: $!\n"; $count++; next };
  $depth = 0;
  while (my $line = <$fh>) {
    chomp $line;
    my $code = code_only($line);
    for my $rule (@rules) {
      my ($name, $re) = @$rule;
      if ($code =~ $re) {
        my $col = $-[0] + 1;
        (my $shown = $line) =~ s/^\s+|\s+$//g;
        printf STDERR "%s:%d:%d: forbidden iOS 13+ API [%s]: %s\n", $file, $., $col, $name, $shown;
        $count++;
        $bad_files{$file} = 1;
      }
    }
  }
  close $fh;
}

my $files = scalar(keys %seen);
if ($count) {
  printf STDERR "ios12-api-scan: %d violation(s) in %d of %d file(s). Use the iOS 12 alternatives in .kiro/steering/ios12.md.\n",
    $count, scalar(keys %bad_files), $files;
  exit 1;
}
printf "ios12-api-scan: OK (%d file(s))\n", $files;
exit 0;
PERL
