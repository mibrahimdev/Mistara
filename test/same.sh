#!/bin/zsh
# same.sh <project> <File> [options]: renders one file the fast way and then with Gradle, and compares every picture and tree, and with options what the texts said.
# Edit the project first: without a change since the last render there is little to prove.
here=${0:A:h}; m=$here/../Mistara.app/Contents/MacOS/Mistara; tree=${1:A}; name=$2; shift 2
part=now; for a in $@; do [[ $a == --* ]] && part=options; done
sums() {
  local all=(${MISTARA_CACHE:-$HOME/Library/Caches/Mistara}/${tree:t}~*/$part/**/${name}Kt/*.(png|json|txt)(N))
  (( $#all )) || { echo "no pictures of $name"; return }
  # The fields, actions and children of a tree come in any order, the names of some objects have a random address, and the package of an option is new in each render.
  for f in $all; do [[ $f == *.json ]] && echo "$(jq -cS 'walk(if type == "object" and (.actions | type) == "string" then .actions |= (split(", ") | sort | join(", ")) else . end | if type == "object" then del(.packageHash) | if .children then .children |= sort else . end else . end)' $f | sed -E 's/(options\.v|MistaraOptionsKt\.V[0-9]+_)[0-9a-f]{8}/\1/g; s/@[0-9a-f]{5,8}//g; s/ComposeView\{[^}]*\}/ComposeView/g' | md5 -q) ${f:t}" || echo "$(md5 -q $f) ${f:t}"; done
}
$m render $tree $name $@ | grep -v '^begun'; fast=$(sums)
$m render $tree $name $@ --gradle | grep -v '^begun'; slow=$(sums)
if [[ $fast == $slow && $fast != no* ]]; then echo "same: $(print -r -- $fast | wc -l | tr -d ' ') files"; else echo DIFFERENT; diff <(print -r -- $fast) <(print -r -- $slow); exit 1; fi
