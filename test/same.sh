#!/usr/bin/env bash
# same.sh <project> <File> [options]: renders one file the fast way and then with Gradle, and compares every picture and tree, and with options what the texts said.
# Edit the project first: without a change since the last render there is little to prove.
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if [ -n "${MISTARA_BIN:-}" ]; then m=$MISTARA_BIN; elif [ "$(uname -s)" = Darwin ]; then m="$here/../Mistara.app/Contents/MacOS/Mistara"; else m="$here/../.build/release/mistara"; fi
tree=$(CDPATH= cd -- "$1" && pwd -P); name=$2; shift 2
part=now; for a in "$@"; do case "$a" in --*) part=options;; esac; done
if [ -n "${MISTARA_CACHE:-}" ]; then cache=$MISTARA_CACHE; elif [ "$(uname -s)" = Darwin ]; then cache="$HOME/Library/Caches/Mistara"; else cache="${XDG_CACHE_HOME:-$HOME/.cache}/mistara"; fi
md5of() { if command -v md5sum > /dev/null 2>&1; then md5sum "$1" | cut -d' ' -f1; else md5 -q "$1"; fi; }
sums() {
  local all=()
  local proj
  for proj in "$cache"/"$(basename "$tree")"~*/; do
    [ -d "$proj" ] || continue
    while IFS= read -r f; do all+=("$f"); done < <(find "$proj$part" -path "*/${name}Kt/*" \( -name '*.png' -o -name '*.json' -o -name '*.txt' \) 2>/dev/null | sort)
  done
  [ "${#all[@]}" -gt 0 ] || { echo "no pictures of $name"; return; }
  # The fields, actions and children of a tree come in any order, the names of some objects have a random address, and the package of an option is new in each render.
  for f in "${all[@]}"; do case "$f" in *.json) echo "$(jq -cS 'walk(if type == "object" and (.actions | type) == "string" then .actions |= (split(", ") | sort | join(", ")) else . end | if type == "object" then del(.packageHash) | if .children then .children |= sort else . end else . end)' "$f" | sed -E 's/(options\.v|MistaraOptionsKt\.V[0-9]+_)[0-9a-f]{8}/\1/g; s/@[0-9a-f]{5,8}//g; s/ComposeView\{[^}]*\}/ComposeView/g' | md5of /dev/stdin) $(basename "$f")";; *) echo "$(md5of "$f") $(basename "$f")";; esac; done
}
"$m" render "$tree" "$name" "$@" | grep -v '^begun'; fast=$(sums)
"$m" render "$tree" "$name" "$@" --gradle | grep -v '^begun'; slow=$(sums)
if [ "$fast" = "$slow" ]; then case "$fast" in no*) echo DIFFERENT; diff <(printf '%s\n' "$fast") <(printf '%s\n' "$slow"); exit 1;; esac; echo "same: $(printf '%s\n' "$fast" | wc -l | tr -d ' ') files"; else echo DIFFERENT; diff <(printf '%s\n' "$fast") <(printf '%s\n' "$slow"); exit 1; fi
