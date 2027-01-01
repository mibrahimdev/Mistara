#!/usr/bin/env bash
# Builds Mistara and checks its reading of Kotlin, of settings, of options and of a picture. Needs no Android tools and no Gradle.
# On macOS it builds Mistara.app; on Linux the mistara command (.build/release/mistara). MISTARA_BIN overrides both.
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
bad=0
if [ -n "${MISTARA_BIN:-}" ]; then
    m=$MISTARA_BIN
elif [ "$(uname -s)" = Darwin ]; then
    "$here/build.sh" > /dev/null || exit 1; m="$here/Mistara.app/Contents/MacOS/Mistara"
else
    swift build -c release --product mistara --package-path "$here" > /dev/null || exit 1; m="$here/.build/release/mistara"
fi

same() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1"; diff <(printf '%s\n' "$3") <(printf '%s\n' "$2") || true; bad=1; fi }
# In-place sed below uses -i.bak (BSD and GNU alike) and drops the .bak file.

if [ "$(uname -s)" = Darwin ]; then
    same "icon: the one that Info.plist names is in the app" "$(basename "$here/Mistara.app/Contents/Resources/$(plutil -extract CFBundleIconFile raw "$here/Mistara.app/Contents/Info.plist").icns")" Mistara.icns
fi
same "previews: plain, over more lines, on one line, own annotation; in a class, an object and a companion; none in a comment, a text or a function" "$("$m" list "$here/test/project" | grep -o '"previews":[^]]*]')" \
  '"previews":["PlainPreview","WideArgumentsPreview","OneLinePreview","OwnAnnotationPreview","SplitArgumentsPreview"]
"previews":["TopPreview","Holder.ClassPreview","Holder.Inner.InnerPreview","Holder.Companion.CompanionPreview","LastPreview"]'
same "previews: a file with a class name of its own, as the renderer calls it" "$("$m" list "$here/test/project" | grep -o 'KindsOfPreviews' | head -1)" KindsOfPreviews
part() { "$m" check "$here/test/$1" | sed -n "/^$2/,/^$3/p" | sed '$d'; }
same "gaps: not the room left in a row that spreads its parts, nor an accepted one; the same gap elsewhere is listed" "$(part gaps SPACE TOUCH)" "$(cat "$here/test/gaps/expected.txt")"
same "gaps: in the rows and between the rows of grids and flow rows, in the columns of a staggered grid; not between parts that stand free" "$(part grids SPACE TOUCH)" "$(cat "$here/test/grids/expected.txt")"
same "paddings: not the room that a field keeps for its label; the same padding on a field without a label is listed" "$(part fields SPACE TOUCH)" "$(cat "$here/test/fields/expected.txt")"
same "a picture of a screen, drawn smaller: its keys are fine, a squeezed one is not, nor a small button beside it" "$(part smaller TOUCH TEXT)" "$(cat "$here/test/smaller/expected.txt")"
same "contrast: emoji have their own colours, a text beside one does not" "$("$m" check "$here/test/emoji" | sed -n '/^CONTRAST/,$p')" "$(cat "$here/test/emoji/expected.txt")"
same "contrast: thin letters with few pixels of one colour are not faint; a pale colour is, where there are pixels enough" "$("$m" check "$here/test/contrast" | sed -n '/^CONTRAST/,$p')" "$(cat "$here/test/contrast/expected.txt")"
same "texts: what a render found, at its own place, a button without room, and which picture was not asked" "$(part texts CUT TALKBACK)" "$(cat "$here/test/texts/expected.txt")"
same "picture: gap, touch size and contrast, with the settings beside it" "$("$m" check "$here/test/pictures" || true)" "$(cat "$here/test/pictures/expected.txt")"
same "screens: cut by the window, squeezed, or no room; not a touch area past the edge or a row that scrolls" "$("$m" check "$here/test/screens" | sed -n '/^CUT/,/^TEXT/p' | sed '$d')" "$(cat "$here/test/screens/expected.txt")"
same "TalkBack: only what can be pressed and has no name" "$("$m" check "$here/test/talkback" | sed -n '/^TALKBACK/,/^CONTRAST/p' | sed '$d')" "$(cat "$here/test/talkback/expected.txt")"
same "TalkBack: the calls that hide what is inside them" "$("$m" cleared "$here/test/project")" "Card.kt:42 Card.kt:45 Card.kt:49"
t=$(mktemp -d); touch "$t/gradlew"; mkdir "$t/app"; cp "$here/test/project/app/src/main/kotlin/demo/Card.kt" "$t/app/"
refuses() { printf '%s\n' "$2" > "$t/mistara.json"; same "settings: $1" "$(MISTARA_CACHE="$t/cache" "$m" review "$t" Card | sed 1d | grep -oF -- "$3")" "$3"; }
refuses "an unknown key" '{"scael": [4]}' 'unknown key "scael"'
refuses "a wrong type" '{"touch": "big"}' '"touch" has the wrong type'
refuses "an accepted gap without a reason" '{"accepted": [{"file": "Card.kt", "space": 10}]}' '"accepted" needs "why" in each entry'
refuses "an empty scale" '{"scale": []}' '"scale" needs numbers above 0'
refuses "a number that is too large" '{"scale": [1e300]}' '"scale" needs numbers above 0, up to 1000'
refuses "a module that is not a path" "{\"module\": \":app'\"}" '"module"'
rm "$t/mistara.json"
# Its age is behind many errors of an old project. This one fails before Gradle starts, so only its build files say the version.
mkdir "$t/gradle"
aged() { same "Kotlin: $1" "$(JAVA_HOME=/nowhere MISTARA_CACHE="$t/cache" "$m" review "$t" Card | grep -oE "(This project has Kotlin [0-9.]+, and )?Mistara supports.* and newer")" "$2"; }
printf '%s\n' '[versions]' 'core-kotlin = "1.13.0"' 'kotlinx = "1.7.0"' 'kotlin = "1.8.0"' > "$t/gradle/libs.versions.toml"; aged "a version that is not supported" "This project has Kotlin 1.8.0, and Mistara supports 2.4.0 and newer"
printf '%s\n' 'kotlin = "2.10.0"' > "$t/gradle/libs.versions.toml"; aged "a newer one gets no note" ""
rm -r "$t/gradle"
printf '%s\n' 'plugins { id("org.jetbrains.kotlin.android") version "2.3.21" apply false }' > "$t/build.gradle.kts"; aged "the version at the plugin" "This project has Kotlin 2.3.21, and Mistara supports 2.4.0 and newer"
rm "$t/build.gradle.kts"; aged "a version that is not found" "Mistara supports Kotlin 2.4.0 and newer"
# A tree of its own: what a library draws, the direction of a padding, and touch areas that lie over each other.
same "library: the spaces inside its parts are not listed, a padding of the project is; a file with the project's name; shared touch areas" "$("$m" check "$here/test/library" || true)" "$(cat "$here/test/library/expected.txt")"
ink="$here/test/contrast/HighPreview_0a1b2c3d_0"
from() { rm -rf "$t/one"; mkdir "$t/one"; cp "$ink.png" "$t/one"; printf '%s\n' '{"scale": [5]}' > "$t/one/mistara.json"; if [ -n "${1:-}" ]; then sed "$1" "$ink.json" > "$t/one/$(basename "$ink").json"; fi }
code() { _c=0; "$m" "$@" > /dev/null 2>&1 || _c=$?; echo "$_c"; }
from 's/"semantics": {/&"disabled": "true",/'
same "contrast: what is disabled is not judged" "$("$m" check "$t/one" | grep '^CONTRAST')" "CONTRAST under 4.5 (large text may go to 3): none"
same "exit code: nothing off" "$(code check "$t/one")" 0
from 's/"name": "Text"/"name": "Box"/;s/"semantics": {/&"editable": "true",/'
same "contrast: what is typed in a field" "$("$m" check "$t/one" | sed -n '/^CONTRAST/,$p')" "$(from s:x:x:; "$m" check "$t/one" | sed -n '/^CONTRAST/,$p')"
from s:x:x:; same "exit code: something is off" "$(code check "$t/one")" 1
says() { same "not checked: $1" "$("$m" check "$t/one" | grep -oF -- "$2") $(code check "$t/one")" "$2 2"; }
same "not checked: the contrast of a text on nothing" "$("$m" check "$here/test/nothing" | grep -oF 'NOT CHECKED The contrast of 1 texts, which stand on nothing, in NothingPreview.') $(code check "$here/test/nothing")" "NOT CHECKED The contrast of 1 texts, which stand on nothing, in NothingPreview. 2"
from ''; says "a picture without a tree" "no tree of elements"
from /densityDpi/d; says "a tree without a density" "do not say their density"
from 's/"densityDpi": [0-9.]*/"densityDpi": 0/'; says "a tree with the density 0" "do not say their density"
from s/semantics/other/; says "a tree without semantics" "The trees have no semantics"
# A newer `android` can name or write things in another way. Silence would then look like a good result.
renamed() { rm -rf "$t/one"; mkdir "$t/one"; cp "$here/test/pictures/"*Preview* "$here/test/pictures/mistara.json" "$t/one"; sed -i.bak "$1" "$t"/one/*Preview*.json; rm -f "$t"/one/*Preview*.json.bak; says "a tree with other names or forms: $1" "$2"; }
for key in name sourceLocation modifiers touchBounds padding actions; do renamed "s/\"$key\":/\"new$key\":/" "parts it cannot read"; done
sed -i.bak 's/"newactions":/"actions":/;s/"touchBounds":/"parameters":/' "$t"/one/*Preview*.json; rm -f "$t"/one/*Preview*.json.bak
same "touch: a tree leaves the touch box out where it is as large as the element" "$("$m" check "$t/one" | grep -A1 ^TOUCH)" "$(grep -A1 ^TOUCH "$here/test/pictures/expected.txt")"
renamed 's/8.0.dp/8dp/' "parts it cannot read"
renamed 's/"children":/"parts":/' "one element and nothing in it"
renamed 's/"text":/"words":/' "The trees have no semantics"
rm -rf "$t/one"; mkdir "$t/one"; says "an empty folder" "No PNG pictures"
rm -rf "$t/one"; says "no folder" "No PNG pictures"
k="$t/app/src/main/kotlin"; mkdir -p "$k/test" "$t/app/src/test/kotlin"
cat > "$k/test/Forms.kt" <<'EOF'
@Composable @Preview fun FirstPreview() {}
@androidx.compose.ui.tooling.preview.Preview @Composable fun FullNamePreview() {}
@Preview // why
@Composable /* how */ fun CommentPreview() {}
EOF
printf '%s' $'package demo\r\n\r\n@Preview\r\n@Composable\r\nfun WindowsPreview() {}\r\n' > "$k/Lines.kt"
cp "$k/test/Forms.kt" "$t/app/src/test/kotlin/Hidden.kt"; cp "$k/Lines.kt" "$k/test/Lines.kt"
same "previews: the annotation after another one, with its full name, before a comment; no package; Windows line ends; a package called test, but not the test folder" \
  "$("$m" list "$t" | grep -o '"previews":[^]]*]' | sort -u)" '"previews":["FirstPreview","FullNamePreview","CommentPreview"]
"previews":["PlainPreview","WideArgumentsPreview","OneLinePreview","SplitArgumentsPreview"]
"previews":["WindowsPreview"]'
# A module can be called test. What is behind a link is not read; the project itself can be one.
mkdir -p "$t/feature/test/src/main/kotlin" "$t/app/src/testDebug"; printf '%s\n' '@Preview @Composable fun ModulePreview() {}' > "$t/feature/test/src/main/kotlin/Module.kt"
cp "$t/feature/test/src/main/kotlin/Module.kt" "$t/app/src/testDebug/Variant.kt"; ln -s "$t/feature/test/src/main/kotlin" "$k/linked"; ln -s "$t" "${t}.link"
same "previews: of a module called test, once, and not of the tests of a variant" "$("$m" list "$t" | grep -oE '[^/]*(Module|Variant)[.]kt')" Module.kt
same "previews: a project behind a link" "$("$m" list "${t}.link" | grep -o '"previews"' | wc -l)" "$("$m" list "$t" | grep -o '"previews"' | wc -l)"
rm "${t}.link" "$k/linked"
wrong() { _want=$1; shift; same "refuses: $*" "$("$m" "$@" 2>&1 | grep -oF -- "$_want" | head -1) $(code "$@")" "$_want 2"; }
export MISTARA_CACHE="$t/cache"
wrong '--bogus is not an option' review "$t" Card --bogus
wrong 'No preview Nothing' review "$t" Card Nothing
wrong 'No file Nothing' review "$t" Nothing
wrong '2 files are called Lines' review "$t" Lines
wrong 'has no gradlew' review "$here/test" Card
wrong 'Mistara does not know' frobnicate
# A render that fails before it starts still makes the project's folder in the cache. A picture without its texts goes there.
JAVA_HOME=/nowhere "$m" review "$t" Card --font 2 > /dev/null 2>&1 || true
kept=""; for _d in "$t"/cache/*; do if [ -d "$_d" ]; then kept="$_d"; break; fi; done
mkdir -p "$kept/options/demo/CardKt"; for e in png json; do cp "$here/test/texts/TreePreview_0a1b2c3d_0.$e" "$kept/options/demo/CardKt/PlainPreview_0a1b2c3d_0.$e"; done
same "not checked: a render with options whose texts said nothing" "$("$m" review "$t" Card --font 2 --keep | grep -oF 'NOT CHECKED 1 pictures did not say') $(code review "$t" Card --font 2 --keep)" "NOT CHECKED 1 pictures did not say 2"
unset MISTARA_CACHE
same "version" "$("$m" --version)" "Mistara $(cat "$here/VERSION")"
same "options: a day and a night preview give one dark version, which keeps its other settings, and a control" "$("$m" plan "$here/test/previews.json" demo.CardKt.TwoPreview --dark --font 2)" \
'day · dark · font 2: backgroundColor = 4294440691L, fontScale = 2.0f, showBackground = true, uiMode = 32, widthDp = 390
control theme: backgroundColor = 4294440691L, fontScale = 2.0f, showBackground = true, widthDp = 390
control font: backgroundColor = 4294440691L, showBackground = true, uiMode = 32, widthDp = 390'
same "options: a whole screen takes the place of the written width" "$("$m" plan "$here/test/previews.json" demo.CardKt.TwoPreview --light --screen phone,320 | grep -v control)" \
'day · light · phone: backgroundColor = 4294440691L, device = "spec:width=411dp,height=891dp", showBackground = true, uiMode = 16
day · light · 320 dp: backgroundColor = 4294440691L, showBackground = true, uiMode = 16, widthDp = 320'
same "options: devices are all screens with two font sizes" "$("$m" plan "$here/test/previews.json" demo.CardKt.TwoPreview --devices --dark | grep -cv control)" 18
same "options: a window with a width and a height" "$("$m" plan "$here/test/previews.json" demo.CardKt.TwoPreview --light --screen 891x480 | grep -v control)" \
'day · light · 891x480 dp: backgroundColor = 4294440691L, device = "spec:width=891dp,height=480dp,dpi=320", showBackground = true, uiMode = 16'
same "classes: the nine screens cover every window size class" "$("$m" classes --devices)" \
'WINDOW width compact: phone, small | medium: foldable, tablet, small-landscape | expanded: phone-landscape, foldable-landscape | large: tablet-landscape | extra-large: desktop
WINDOW height compact: phone-landscape, small-landscape | medium: phone, foldable, tablet-landscape, small, foldable-landscape | expanded: tablet, desktop'
same "classes: both sides of each limit" "$("$m" classes --breakpoints)" \
'WINDOW width compact: 599x800, 411x899, 411x900 | medium: 600x800, 839x800 | expanded: 840x800, 1199x800, 891x479, 891x480 | large: 1200x800, 1599x800 | extra-large: 1600x800
WINDOW height compact: 891x479 | medium: 599x800, 600x800, 839x800, 840x800, 1199x800, 1200x800, 1599x800, 1600x800, 891x480, 411x899 | expanded: 411x900'
for size in 0 5000 891x 891x480x2 x480; do same "options: not a screen: $size" "$("$m" review . Card --screen "$size" | grep -o 'does not know')" 'does not know'; done
same "options: a screen it does not know" "$("$m" review . Card --screen big | grep -o 'does not know "big"')" 'does not know "big"'
if [ "$(uname -s)" != Darwin ]; then
    # Linux only: no sheet picture yet, a copied binary with Compile.java beside it, and the XDG cache folder.
    same "sheet: not supported on Linux" "$("$m" review "$here/test/project" Card --sheet "$t/sheet.png") $(code review "$here/test/project" Card --sheet "$t/sheet.png")" "--sheet is not supported on Linux yet. 2"
    mkdir "$t/pkg"; cp "$m" "$t/pkg/mistara"; cp "$here/Resources/Compile.java" "$t/pkg/Compile.java"
    same "packaged: a copied binary with Compile.java beside it still checks pictures" "$(cd "$t/pkg" && ./mistara check "$here/test/pictures" | head -1)" "1 previews, 5 spaces"
    rm "$t/pkg/Compile.java"
    same "packaged: without Compile.java beside it, listing previews still works" "$(cd "$t/pkg" && ./mistara list "$here/test/project" | grep -c PlainPreview)" 1
    env -u MISTARA_CACHE JAVA_HOME=/nowhere XDG_CACHE_HOME="$t/xdg" "$m" review "$t" Card > /dev/null 2>&1 || true
    same "cache: XDG_CACHE_HOME is honoured on Linux" "$(ls "$t/xdg/mistara" 2>/dev/null | grep -c '~')" 1
fi
rm -rf "$t"
exit "$bad"
