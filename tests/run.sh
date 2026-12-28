#!/usr/bin/env bash
# Test suite for webpopt. Plain Bash, no framework.
# Usage: tests/run.sh        (needs cwebp, webpinfo, dwebp, jpegtran, file)
# shellcheck disable=SC2016  # check ... eval '...' is expanded later on purpose
set -u
export LC_ALL=C

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname "$here")
webpopt="$root/bin/webpopt"
fixtures="$here/fixtures"

for dep in cwebp webpinfo dwebp jpegtran file sha256sum; do
  command -v "$dep" >/dev/null 2>&1 || {
    echo "missing test dependency: $dep (Fedora: sudo dnf install libwebp-tools libjpeg-turbo-utils file; Arch/CachyOS: sudo pacman -S libwebp-utils libjpeg-turbo file)" >&2
    exit 3
  }
done

tmp=$(mktemp -d)
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
pass=0
failed=0
rc=0

ok()  { pass=$((pass + 1)); printf 'ok   - %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf 'FAIL - %s\n' "$1"; }
check() { # check DESCRIPTION COMMAND...
  local d=$1
  shift
  if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi
}

fresh() { # new working directory with pristine fixtures; cd into it
  w=$(mktemp -d "$tmp/case.XXXXXX")
  cp "$fixtures"/* "$w/"
  cd "$w" || exit 1
}
run()    { "$webpopt" --no-config "$@" >"$tmp/out" 2>"$tmp/err"; rc=$?; return "$rc"; }
dims()   { webpinfo "$1" 2>/dev/null | awk '/^ *Width:/ {w=$2} /^ *Height:/ {h=$2} END {print w "x" h}'; }
size()   { stat -c %s "$1"; }
sums()   { sha256sum "$@" 2>&1; }
said()   { grep -Eq -- "$1" "$tmp/out"; }      # stdout of the last run matches
warned() { grep -Eq -- "$1" "$tmp/err"; }      # stderr of the last run matches
outputs() { find . \( -name '*.webp' -o -name '.webpopt*' \) | sort | tr '\n' ' '; }
no_temp() { ! find . -name '.webpopt.????????' | grep -q .; }
pixel()  { # pixel FILE first|last -> "R G B"
  dwebp "$1" -ppm -o "$tmp/px.ppm" >/dev/null 2>&1
  if [[ $2 == first ]]; then
    tail -c +$(($(head -n 3 "$tmp/px.ppm" | wc -c) + 1)) "$tmp/px.ppm" | head -c 3 | od -An -tu1
  else
    tail -c 3 "$tmp/px.ppm" | od -An -tu1
  fi | tr -s ' ' | sed 's/^ //'
}
is_red()  { local r b; read -r r _ b <<<"$1"; ((r > 200 && b < 60)); }
is_blue() { local r b; read -r r _ b <<<"$1"; ((b > 200 && r < 60)); }
is_color() { "is_$1" "$2"; }
set_byte() { printf '%b' "\\x$(printf '%02x' "$3")" | dd of="$1" bs=1 seek="$2" conv=notrunc 2>/dev/null; }

# --- basic conversion and source preservation ------------------------------
fresh
before=$(sums photo.jpg alpha.png)
run photo.jpg alpha.png
check "converts JPEG and PNG, exit 0" test "$rc" -eq 0
check "photo.webp created" test -s photo.webp
check "WebP is smaller than the JPEG" test "$(size photo.webp)" -lt "$(size photo.jpg)"
check "dimensions unchanged without resize" test "$(dims photo.webp)" = 320x240
check "originals untouched" test "$(sums photo.jpg alpha.png)" = "$before"
check "transparency preserved" bash -c "webpinfo alpha.webp | grep -Eq 'Alpha: *1'"
check "no temp files left behind" no_temp

# --- repeated runs ----------------------------------------------------------
made=$(sums photo.webp alpha.webp)
run photo.jpg alpha.png
check "second run skips up-to-date files" said "^skip .*photo.jpg .*up to date"
check "second run rewrites nothing" test "$(sums photo.webp alpha.webp)" = "$made"
run -r .
check "directory rerun adds no new outputs for converted files" test ! -e photo-1.webp -a ! -e alpha-1.webp
run --force photo.jpg
check "--force re-encodes" said "^ok "
touch -d '+2 seconds' photo.jpg
run -q 30 photo.jpg
check "changed source is re-encoded into the same output" \
  bash -c "test ! -e photo-1.webp && test \"\$(sha256sum photo.webp)\" != '$(printf '%s\n' "$made" | head -n 1)'"
check "originals untouched after reruns" test "$(sums alpha.png)" = "$(printf '%s\n' "$before" | tail -n 1)"
run fake.jpg
check "non-image with .jpg extension is skipped, exit 0" test "$rc" -eq 0
check "non-image skip is reported" said "not a JPEG or PNG"
check "no output for non-image" test ! -e fake.webp

# --- compression skips: an ineffective WebP is never kept --------------------
fresh
before=$(sums tiny.png)
run tiny.png
check "WebP that is not smaller: exit 0" test "$rc" -eq 0
check "WebP that is not smaller: clear skip" said "^skip .*WebP not smaller.*keep using the original"
check "WebP that is not smaller: nothing written" test -z "$(outputs)"
check "WebP that is not smaller: source untouched" test "$(sums tiny.png)" = "$before"
run --force tiny.png
check "--force does not keep an inferior WebP either" test -z "$(outputs)"
check "--force still reports the skip" said "^skip "
run tiny.png
check "compression skip is repeatable" test -z "$(outputs)"
run --min-savings 99 photo.jpg
check "--min-savings: insufficient saving is discarded" test ! -e photo.webp
check "--min-savings: reason is reported" said "saves less than 99%"
check "original still present" test -s photo.jpg
run photo.jpg
old=$(sums photo.webp)
touch -d '+2 seconds' photo.jpg
run --min-savings 99 photo.jpg
check "rejected re-encode leaves the previous output alone" test "$(sums photo.webp)" = "$old"
check "rejected re-encode flags the stale output" said "out of date"

# --- output name collisions -------------------------------------------------
fresh
cp alpha.png photo.png             # same stem as photo.jpg, different image
before=$(sums photo.jpg photo.png)
run photo.jpg photo.png
check "colliding sources get photo.webp and photo-1.webp" \
  test "$(outputs)" = "./.webpopt-names ./photo-1.webp ./photo.webp "
check "first source keeps the plain name" test "$(dims photo.webp)" = 320x240
check "second source gets the suffix" test "$(dims photo-1.webp)" = 200x120
check "collision sources untouched" test "$(sums photo.jpg photo.png)" = "$before"
made=$(sums photo.webp photo-1.webp)
run photo.png photo.jpg            # other order
check "rerun in another order is a no-op" test "$(sums photo.webp photo-1.webp)" = "$made"
check "rerun reports both as up to date" test "$(grep -c 'up to date' "$tmp/out")" = 2
check "rerun creates no extra names" test "$(outputs)" = "./.webpopt-names ./photo-1.webp ./photo.webp "
touch -d '+2 seconds' photo.png
run -q 30 photo.png
check "changed source is re-encoded under its own name" said "photo.png -> ./photo-1.webp"
check "the other output is not touched" \
  test "$(sums photo.webp)" = "$(printf '%s\n' "$made" | head -n 1)"
run -f .
check "--force directory run keeps the same names" \
  test ! -e photo-2.webp -a "$(dims photo.webp)" = 320x240 -a "$(dims photo-1.webp)" = 200x120

fresh
rm -f fake.jpg odd-rotated.jpg rotated.jpg tiny.png alpha.png
cp "$fixtures/alpha.png" photo.png
run .
check "directory scan names collisions deterministically (sorted)" \
  test "$(dims photo.webp)" = 320x240 -a "$(dims photo-1.webp)" = 200x120

fresh
cp alpha.png photo.png
cp photo.jpg photo-1.jpg
run photo.jpg photo.png photo-1.jpg
check "suffix never takes the name of a real photo-1 source" \
  test "$(dims photo-1.webp)" = 320x240 -a "$(dims photo-2.webp)" = 200x120

fresh
printf 'someone else made this\n' >photo.webp
touch -d '-1 hour' photo.webp
printf 'and this\n' >photo-1.webp
theirs=$(sums photo.webp photo-1.webp)
run photo.jpg
check "unrelated existing .webp files are never overwritten" test "$(sums photo.webp photo-1.webp)" = "$theirs"
check "the source gets the next free name instead" test "$(dims photo-2.webp)" = 320x240
run -f photo.jpg
check "still not overwritten with --force" test "$(sums photo.webp photo-1.webp)" = "$theirs"
check "and no further names appear" test ! -e photo-3.webp

fresh
mkdir a b out
cp photo.jpg a/photo.jpg
cp alpha.png b/photo.png
run -o out a/photo.jpg b/photo.png
check "collision across directories into one --output-dir" \
  test "$(dims out/photo.webp)" = 320x240 -a "$(dims out/photo-1.webp)" = 200x120
touch -d '+2 seconds' b/photo.png
run -o out b/photo.png
check "later single-file run still maps to its own output" \
  test "$(dims out/photo.webp)" = 320x240 -a "$(dims out/photo-1.webp)" = 200x120 -a ! -e out/photo-2.webp

fresh
run photo.jpg
rm .webpopt-names                  # e.g. outputs made by webpopt 0.1.0
made=$(sums photo.webp)
run photo.jpg
check "up-to-date output without a record is adopted" said "up to date"
check "adopted output is not duplicated or rewritten" test ! -e photo-1.webp -a "$(sums photo.webp)" = "$made"
check "adoption is recorded" grep -q "^photo.webp	photo.jpg$" .webpopt-names

# --- resize -----------------------------------------------------------------
fresh
run -w 100 photo.jpg
check "resize to max width keeps aspect ratio" test "$(dims photo.webp)" = 100x75
run -f -H 60 photo.jpg
check "resize to max height keeps aspect ratio" test "$(dims photo.webp)" = 80x60
run -f -w 100 -H 30 photo.jpg
check "tighter of width/height limit wins" test "$(dims photo.webp)" = 40x30
run -f -w 5000 -H 5000 photo.jpg
check "never upscales" test "$(dims photo.webp)" = 320x240

# --- orientation ------------------------------------------------------------
# rotated.jpg is 32x16 (left half red, right half blue) with the EXIF
# orientation value at byte offset 30. Check all eight values.
fresh
for spec in 1:32x16:red:blue 2:32x16:blue:red 3:32x16:blue:red 4:32x16:red:blue \
            5:16x32:red:blue 6:16x32:red:blue 7:16x32:blue:red 8:16x32:blue:red; do
  IFS=: read -r o d first last <<<"$spec"
  cp rotated.jpg "o$o.jpg"
  set_byte "o$o.jpg" 30 "$o"
  run "o$o.jpg"
  check "orientation $o: size $d" test "$(dims "o$o.webp")" = "$d"
  check "orientation $o: starts $first, ends $last" \
    eval 'is_color "$first" "$(pixel "o$o.webp" first)" && is_color "$last" "$(pixel "o$o.webp" last)"'
done
run -f -w 8 rotated.jpg
check "resize uses the rotated dimensions" test "$(dims rotated.webp)" = 8x16

# odd-rotated.jpg is 40x20 with orientation 6: 20 is not a multiple of the JPEG
# block size, so it cannot be rotated without dropping edge pixels. It must be
# skipped, never trimmed.
fresh
before=$(sums odd-rotated.jpg)
run odd-rotated.jpg
check "non-lossless rotation: exit 0" test "$rc" -eq 0
check "non-lossless rotation: clear skip" said "^skip .*without losing edge pixels.*keep using the original"
check "non-lossless rotation: nothing written" test -z "$(outputs)"
check "non-lossless rotation: source untouched" test "$(sums odd-rotated.jpg)" = "$before"
run -n odd-rotated.jpg
check "--dry-run predicts the rotation skip" said "^skip .*without losing edge pixels"
run -f -w 10 odd-rotated.jpg
check "still skipped with --force and resize" test -z "$(outputs)"
cp odd-rotated.jpg plain.jpg
set_byte plain.jpg 31 1            # big-endian EXIF: value byte at offset 31
run plain.jpg
check "same image without rotation converts at full size" test "$(dims plain.webp)" = 40x20

# --- quality / effort / config ---------------------------------------------
fresh
run -q 80 photo.jpg; s80=$(size photo.webp)
run -f -q 20 -e 2 photo.jpg; s20=$(size photo.webp)
check "lower quality gives a smaller file" test "$s20" -lt "$s80"
run -q 101 photo.jpg
check "invalid quality is a usage error (exit 2)" test "$rc" -eq 2
run -e 7 photo.jpg
check "invalid effort is a usage error (exit 2)" test "$rc" -eq 2
run --bogus photo.jpg
check "unknown option is a usage error (exit 2)" test "$rc" -eq 2
run -q
check "option without a value is a usage error (exit 2)" test "$rc" -eq 2

fresh
printf '# project prefs\nquality = 20\nmax_width=100   # cap\n' >.webpopt.conf
"$webpopt" photo.jpg >"$tmp/out" 2>&1
check "config file is discovered and applied" test "$(dims photo.webp)" = 100x75
mkdir sub && cp photo.jpg sub/deep.jpg
(cd sub && "$webpopt" deep.jpg >/dev/null 2>&1)
check "config file is found from a sub-directory" test "$(dims sub/deep.webp)" = 100x75
"$webpopt" -f -w 50 photo.jpg >/dev/null 2>&1
check "command line overrides config" test "$(dims photo.webp)" = 50x38
"$webpopt" -f --no-config photo.jpg >/dev/null 2>&1
check "--no-config ignores the config file" test "$(dims photo.webp)" = 320x240

printf 'quality = $(touch %s/pwned)\n' "$tmp" >.webpopt.conf
"$webpopt" -f photo.jpg >/dev/null 2>&1
check "malformed config is rejected (exit 2)" test $? -eq 2
check "config file is never executed" test ! -e "$tmp/pwned"
printf 'colour = 3\n' >.webpopt.conf
"$webpopt" -f photo.jpg >/dev/null 2>&1
check "unknown config key is rejected (exit 2)" test $? -eq 2

# --- per-site config: max_width, output_dir, --init ----------------------
fresh
printf 'max_width = 100\n' >.webpopt.conf
"$webpopt" photo.jpg >/dev/null 2>&1
check "per-site max_width is used" test "$(dims photo.webp)" = 100x75
"$webpopt" -f -w 60 photo.jpg >/dev/null 2>&1
check "-w overrides per-site max_width" test "$(dims photo.webp)" = 60x45
small=$(mktemp -d "$tmp/small.XXXXXX"); cp "$fixtures/photo.jpg" "$small/"
printf 'max_width = 5000\n' >"$small/.webpopt.conf"
(cd "$small" && "$webpopt" photo.jpg >/dev/null 2>&1)
check "max_width larger than the image does not upscale" test "$(dims "$small/photo.webp")" = 320x240
printf 'max_width = abc\n' >.webpopt.conf
"$webpopt" -f photo.jpg >"$tmp/out" 2>"$tmp/err"; rc=$?
check "invalid max_width in config fails with exit 2 and names the file" \
  eval 'test "$rc" -eq 2 && warned "\.webpopt\.conf:1: .max_width. must be a non-negative integer"'
"$webpopt" -f --config "$tmp/does-not-exist.conf" photo.jpg >"$tmp/out" 2>"$tmp/err"; rc=$?
check "missing --config file fails with exit 2 and a clear message" \
  eval 'test "$rc" -eq 2 && warned "cannot read config file"'

fresh
mkdir -p site/source-assets/img site/wp-content/themes/t
cp photo.jpg site/source-assets/img/
printf 'max_width = 100\noutput_dir = source-assets/webp\n' >site/.webpopt.conf
before=$(sums site/source-assets/img/photo.jpg)
(cd site && "$webpopt" source-assets/img/photo.jpg >"$tmp/out" 2>"$tmp/err")
check "config output_dir is relative to the config file" test -s site/source-assets/webp/photo.webp
check ".webpopt-names is written beside the outputs, outside the theme" \
  eval 'test -s site/source-assets/webp/.webpopt-names && test -z "$(find site/wp-content -type f)"'
check "original is untouched and stays in source-assets" test "$(sums site/source-assets/img/photo.jpg)" = "$before"
check "success prints the Media Library import step" grep -q "Media Library as an attachment" "$tmp/out"
(cd site && "$webpopt" -o other source-assets/img/photo.jpg >/dev/null 2>&1)
check "-o overrides config output_dir" test -s site/other/photo.webp
printf 'output_dir = /abs\n' >site/.webpopt.conf
(cd site && "$webpopt" source-assets/img/photo.jpg >"$tmp/out" 2>"$tmp/err"); rc=$?
check "absolute output_dir in config is rejected (exit 2)" test "$rc" -eq 2
printf 'output_dir = ../up\n' >site/.webpopt.conf
(cd site && "$webpopt" source-assets/img/photo.jpg >"$tmp/out" 2>"$tmp/err"); rc=$?
check "output_dir with .. is rejected (exit 2)" test "$rc" -eq 2
rm site/.webpopt.conf
run -o site/wp-content/themes/t site/source-assets/img/photo.jpg
check "writing into a theme still works but warns" \
  eval 'test "$rc" -eq 0 && warned "inside a WordPress theme"'

fresh
"$webpopt" --init -w 800 -o source-assets/webp >"$tmp/out" 2>"$tmp/err"; rc=$?
check "--init creates .webpopt.conf" test "$rc" -eq 0 -a -s .webpopt.conf
check "--init writes max_width and output_dir" \
  eval 'grep -q "^max_width = 800$" .webpopt.conf && grep -q "^output_dir = source-assets/webp$" .webpopt.conf'
"$webpopt" photo.jpg >/dev/null 2>&1
check "a config written by --init is accepted and applied" test "$(dims source-assets/webp/photo.webp)" = 320x240
"$webpopt" --init >"$tmp/out" 2>"$tmp/err"; rc=$?
check "--init refuses to overwrite (exit 2)" test "$rc" -eq 2
rm .webpopt.conf
"$webpopt" --init >/dev/null 2>&1
check "--init without -w defaults max_width to 1920" grep -q "^max_width = 1920$" .webpopt.conf
rm .webpopt.conf
"$webpopt" --init -o /abs >"$tmp/out" 2>"$tmp/err"; rc=$?
check "--init rejects an absolute -o (exit 2), writes nothing" test "$rc" -eq 2 -a ! -e .webpopt.conf

check "--help documents the Media Library import and --init" \
  eval '"$webpopt" --help | grep -q "Media Library as an attachment" && "$webpopt" --help | grep -q -- "--init"'
check "no 'reference the .webp' wording remains in docs or skill" \
  eval '! grep -rniE "reference the \.webp|before referencing|point the page at" "$root/README.md" "$root/CONTRACT.md" "$root/examples" "$root/skills" "$root/bin"'
check "SKILL.md tells agents to use the attachment ID and keep originals outside the theme" \
  eval 'grep -q "attachment ID" "$root/skills/webp-optimizer/SKILL.md" && grep -q "outside the theme" "$root/skills/webp-optimizer/SKILL.md"'

# --- batch / output dir / odd names ----------------------------------------
fresh
mkdir -p "site/img/sub dir" out
cp photo.jpg "site/img/hero image.jpg"
cp alpha.png "site/img/sub dir/-logo.PNG"
cp photo.jpg "site/img/sub dir/shot.jpeg"
run site/img
check "non-recursive batch converts only the top level" \
  test -s "site/img/hero image.webp" -a ! -e "site/img/sub dir/shot.webp"
run -r site/img
check "recursive batch handles spaces, dashes and upper-case extensions" \
  test -s "site/img/sub dir/shot.webp" -a -s "site/img/sub dir/-logo.webp"
run -r -o out site/img
check "--output-dir mirrors the directory structure" \
  test -s "out/hero image.webp" -a -s "out/sub dir/shot.webp"
cp photo.jpg ./-dash.jpg
run -- -dash.jpg
check "file name starting with a dash" test -s ./-dash.webp

fresh
run -n -r .
check "--dry-run writes nothing" test -z "$(outputs)"
check "--dry-run reports planned work" said "^would "

# --- error handling ---------------------------------------------------------
fresh
run nope.jpg
check "missing input fails with exit 1" test "$rc" -eq 1
run nope.jpg photo.jpg
check "a failure does not stop the remaining files" test "$rc" -eq 1 -a -s photo.webp
head -c 2000 photo.jpg >broken.jpg
run broken.jpg
check "corrupt JPEG fails with exit 1" test "$rc" -eq 1
check "corrupt JPEG is reported and leaves no output" eval 'warned "FAILED .*broken.jpg" && test ! -e broken.webp'
check "failed run leaves no temp files" no_temp
tabbed=$(printf 'tab\tname.jpg')
cp photo.jpg "$tabbed"
run "$tabbed"
check "file name with a tab is rejected (exit 1), nothing written" \
  eval 'test "$rc" -eq 1 && warned "tabs or newlines" && test ! -e "${tabbed%.jpg}.webp"'
if [[ $(id -u) -ne 0 ]]; then
  mkdir ro && cp alpha.png ro/ && chmod 555 ro
  run ro/alpha.png
  check "unwritable directory fails with exit 1" test "$rc" -eq 1
  chmod 755 ro
  cp alpha.png secret.png && chmod 000 secret.png
  run secret.png
  check "unreadable file fails with exit 1" test "$rc" -eq 1
fi
PATH=/nonexistent "$BASH" "$webpopt" --no-config photo.jpg >/dev/null 2>&1
check "missing cwebp is reported with exit 3" test $? -eq 3
run
check "no input is a usage error (exit 2)" test "$rc" -eq 2

# --- responsive sets (--set) -------------------------------------------------
fresh
before=$(sums ./*.png ./*.jpg)
run --set 100 -o out photo.jpg
m=out/photo.manifest.json
check "--set writes the slot at 1x and 2x, never above the source" \
  eval 'test "$rc" -eq 0 && test "$(dims out/photo-100w.webp)" = 100x75 && test "$(dims out/photo-200w.webp)" = 200x150 && test "$(find out -name "*.webp" | wc -l)" -eq 2'
check "--set manifest: srcset, sizes, width and height of the biggest file" \
  eval 'grep -qF "\"srcset\": \"photo-100w.webp 100w, photo-200w.webp 200w\"" $m && grep -qF "\"sizes\": \"(max-width: 100px) 100vw, 100px\"" $m && grep -qF "\"width\": 200," $m && grep -qF "\"height\": 150," $m'
if command -v python3 >/dev/null 2>&1; then check "--set manifest is valid JSON" python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$m"; fi
check "--set leaves sources and no temp files" eval 'test "$before" = "$(sums ./*.png ./*.jpg)" && no_temp'
# shellcheck disable=SC2034  # read inside the eval below
stamp=$(stat -c %Y%i "$m")
run --set 100 -o out photo.jpg
check "--set again is up to date" eval 'said "^skip .*up to date" && test "$stamp" = "$(stat -c %Y%i "$m")"'
run --set 120 -o out photo.jpg
check "--set with another slot builds again" eval 'said "^ok" && test -f out/photo-240w.webp'
rm out/photo-240w.webp; run --set 120 -o out photo.jpg
check "--set restores a missing file of the set" test -f out/photo-240w.webp
run --set 1000 -o big photo.jpg
check "--set never upscales and names the small source" \
  eval 'said "^small " && test "$(dims big/photo-320w.webp)" = 320x240 && test "$(find big -name "*.webp" | wc -l)" -eq 1'
run --set 100x150 -o crop photo.jpg
check "--set WxH: a cropped photo is sized by the box height" \
  eval 'grep -qF "\"sizes\": \"(max-width: 100px) max(100vw, 200px), 200px\"" crop/photo.manifest.json && grep -qF "\"drawn_width\": 200" crop/photo.manifest.json && test -f crop/photo-200w.webp && test -f crop/photo-320w.webp'
run --set 60 --kind logo --url-prefix /img/ -o logo tiny.png alpha.png
check "--kind logo: three densities, lossless kept when it is smaller, prefix in srcset" \
  eval 'test -f logo/alpha-180w.webp && grep -q "\"lossless\": true" logo/tiny.manifest.json && grep -qF "/img/alpha-60w.webp 60w" logo/alpha.manifest.json'
run --set 100 -o turned rotated.jpg
check "--set turns a rotated photo upright" eval 'test "$rc" -eq 0 && test "$(dims turned/rotated-16w.webp)" = 16x32'
run --set 100 -o turned odd-rotated.jpg
check "--set skips a photo it cannot turn exactly" eval 'said "^skip" && test ! -e turned/odd-rotated.manifest.json'
run --set 300 --max-bytes 100 -o tight photo.jpg
check "--set fails above --max-bytes and leaves nothing behind" eval 'test "$rc" -eq 1 && warned "above the limit" && test -z "$(find tight -type f)"'
size80=$(size big/photo-320w.webp)
run --set 1000 --max-bytes $((size80 - 1)) -o lower photo.jpg
check "--set lowers the quality to fit --max-bytes" eval 'test "$rc" -eq 0 && (($(size lower/photo-320w.webp) < size80))'
cp photo.jpg 'my photo, 1.jpg'; run --set 100 -o out 'my photo, 1.jpg'
check "--set percent-encodes names in srcset" grep -qF 'my%20photo%2C%201-100w.webp 100w' 'out/my photo, 1.manifest.json'
mkdir hand && echo mine >hand/photo-100w.webp; run --set 100 -o hand photo.jpg
check "--set never overwrites a file it did not make" eval 'test "$rc" -eq 1 && test "$(cat hand/photo-100w.webp)" = mine'
mkdir other && cp alpha.png other/photo.png; run --set 100 -o out other/photo.png
check "--set refuses a second source with the same name" eval 'test "$rc" -eq 1 && warned "already belongs to"'
run --set 100 -o grow photo.jpg; echo mine >grow/photo-240w.webp; run --set 120 -o grow photo.jpg
check "--set never overwrites a foreign file when a set grows" eval 'test "$rc" -eq 1 && test "$(cat grow/photo-240w.webp)" = mine'
cp alpha.png photo-100w.png; before=$(sums grow/photo-100w.webp); run -f -o grow photo-100w.png
check "a plain conversion never takes a file of a set" eval 'test -f grow/photo-100w-1.webp && test "$before" = "$(sums grow/photo-100w.webp)"'
cp photo.jpg 'R&D.jpg'; mkdir amp; echo mine >'amp/R&D-100w.webp'; run --set 100 -o amp 'R&D.jpg'
check "--set checks names with an ampersand" eval 'test "$rc" -eq 1 && test "$(cat "amp/R&D-100w.webp")" = mine'
cp alpha.png odd-rotated.png; run --set 100 -o free odd-rotated.jpg odd-rotated.png
check "a skipped source does not block its name" eval 'test "$rc" -eq 0 && test -f free/odd-rotated.manifest.json'
rm grow/.webpopt-names; run --set 100 -o grow photo.jpg
check "--set without its records overwrites nothing" eval 'test "$rc" -eq 1 && warned "was not made by"'
run --set 1440 --bleed -o wide photo.jpg
check "--set --bleed: sizes is the whole viewport" grep -qF '"sizes": "100vw"' wide/photo.manifest.json
run --set 40 --widths 20,30 -o low photo.jpg
check "--set uses small ladder widths as given" test -f low/photo-20w.webp
run --set 100 -n odd-rotated.jpg
check "--set --dry-run skips what the real run skips" eval 'said "^skip" && ! said "^would  "'
run --set 100 -n -o new photo.jpg other/photo.png
check "--set --dry-run finds two sources with one name" eval 'test "$rc" -eq 1 && warned "already belongs to"'
printf 'quality = 60\n' >.webpopt.conf; "$webpopt" --set 60 --kind logo -o conflogo photo.jpg >/dev/null 2>&1; rm .webpopt.conf
check "--kind logo keeps the quality of the config file" grep -q 'logo q60 ' conflogo/photo.manifest.json
run --set '' photo.jpg
check "--set with an empty width is a usage error" test "$rc" -eq 2
mkdir ini && (cd ini && "$webpopt" --init --dry-run >/dev/null)
check "--init --dry-run writes nothing" test ! -e ini/.webpopt.conf
run -o out photo.jpg
check "a plain .webp and a set of the same source live side by side" eval 'test "$rc" -eq 0 && test -f out/photo.webp && test -f $m'
run --set 100 -n -o none photo.jpg
check "--set --dry-run writes nothing" eval 'said "^would .*widths 100 200" && test ! -e none'
printf 'max_width = 50\n' >.webpopt.conf; "$webpopt" --set 100 -o conf photo.jpg >/dev/null 2>&1
check "--set ignores max_width of the config file" eval 'test -f conf/photo-200w.webp'
for bad in '--set 0' '--set 10x' '--set 10 --kind x' '--set 10 --widths 1,,2' '--set 10 -w 5' '--set 10 --max-bytes x' '--bleed' '--kind logo'; do
  # shellcheck disable=SC2086
  run $bad photo.jpg
  check "usage error: $bad" test "$rc" -eq 2
done
run --set 10 --url-prefix 'a, b' photo.jpg
check "usage error: a prefix that would break srcset" test "$rc" -eq 2

# --- packaging sanity -------------------------------------------------------
check "bin/webpopt and the skill script are the same file" \
  test "$root/bin/webpopt" -ef "$root/skills/webp-optimizer/scripts/webpopt"
check "SKILL.md has a name in its front matter" \
  eval 'head -n 5 "$root/skills/webp-optimizer/SKILL.md" | grep -q "^name: webp-optimizer$"'
check "SKILL.md has a description in its front matter" \
  grep -q '^description: ' "$root/skills/webp-optimizer/SKILL.md"
check "--version prints the version" \
  eval '"$webpopt" --version | grep -Eq "^webpopt [0-9]+\.[0-9]+\.[0-9]+$"'

printf '\n%d passed, %d failed\n' "$pass" "$failed"
((failed == 0))
