# webpopt

[![tests](https://github.com/yassermaina/webpopt/actions/workflows/tests.yml/badge.svg)](https://github.com/yassermaina/webpopt/actions/workflows/tests.yml)

A small command-line tool (Fedora and Arch/CachyOS) that converts JPEG and PNG images to
optimized WebP, plus a portable **Agent Skill** so coding agents (Claude Code,
Codex CLI and other skill-compatible agents) can prepare website images the
same way.

- One Bash script on top of `cwebp` (libwebp). No ImageMagick, no runtime.
- Quality **80**, compression effort **6** by default; both configurable.
- Optional shrink-to-fit resize: no cropping, aspect ratio kept, never upscales.
- Keeps transparency, applies EXIF orientation losslessly, never touches the originals.
- Skips work that is not needed and discards a WebP that is not smaller.
- Builds responsive sets: several sizes per photo with ready `srcset`, `sizes`, width and height.
- Never overwrites a `.webp` it did not create; name clashes get `photo-1.webp`, `photo-2.webp`, ….

## Install (Fedora, Arch/CachyOS)

```sh
curl -fsSLO https://github.com/yassermaina/webpopt/releases/download/v0.3.0/webpopt-0.3.0.tar.gz
curl -fsSLO https://github.com/yassermaina/webpopt/releases/download/v0.3.0/webpopt-0.3.0.tar.gz.sha256
sha256sum -c webpopt-0.3.0.tar.gz.sha256
tar xzf webpopt-0.3.0.tar.gz && cd webpopt-0.3.0
./install.sh --skill claude        # drop --skill to install the CLI only
```

`install.sh` copies `webpopt` to `~/.local/bin` and, if `cwebp`, `jpegtran` or
`file` is missing, installs `libwebp-tools`, `libjpeg-turbo-utils` and `file`
with `sudo dnf` (Fedora) or `libwebp-utils`, `libjpeg-turbo` and `file` with
`sudo pacman` (Arch/CachyOS). Use `--no-deps` to skip that, `--bin-dir DIR` to choose another
location, and `./install.sh --help` for the rest.

From a clone it is the same: `git clone https://github.com/yassermaina/webpopt && cd webpopt && ./install.sh`.

On other distributions install the equivalent packages yourself (`webp`,
`libjpeg-turbo-progs`/`libjpeg-turbo`, `file`) and run `./install.sh --no-deps`.
On Arch/CachyOS, `cwebp`, `dwebp` and `webpinfo` come from `libwebp-utils` and
`jpegtran` from `libjpeg-turbo`; the tests also need those two packages.

## Usage

```
webpopt [options] <file|directory>...
```

| Option | Meaning |
| --- | --- |
| `-q, --quality N` | Quality 0-100 (default 80; a logo set 85) |
| `-e, --effort N` | Compression effort 0-6 (default 6: smallest, slowest) |
| `-w, --max-width N` | Shrink to fit this width |
| `-H, --max-height N` | Shrink to fit this height |
| `-o, --output-dir DIR` | Write `.webp` files to DIR (default: next to each source) |
| `-r, --recursive` | Recurse into sub-directories |
| `--lossless` | Lossless encoding (flat-color PNG artwork) |
| `--metadata MODE` | `none`, `icc` (default) or `all` |
| `--min-savings P` | Keep the WebP only if at least P% smaller (default 0) |
| `-f, --force` | Re-encode even when the `.webp` is up to date |
| `-n, --dry-run` | Show what would happen, write nothing |
| `--config FILE` / `--no-config` | Choose or ignore the config file |
| `--init` | Write a starter `.webpopt.conf` here (uses `-w`, `-o`, `-q`, `-e`; `max_width` defaults to 1920); refuses to overwrite |
| `--set W[xH]` | Build a responsive set for an image shown at most W px wide (see below) |
| `-Q, --quiet` | Only warnings and errors |

Examples:

```sh
webpopt photo.jpg                      # -> photo.webp next to it
webpopt -w 1600 hero.png               # at most 1600 px wide, never upscaled
webpopt -q 70 -e 4 a.jpg b.png         # custom quality and effort
webpopt -r static/img                  # whole tree, in place
webpopt -r -o public/img src/img       # mirror the tree into another directory
webpopt -n -r .                        # dry run
```

Output:

```
ok       src/img/hero.jpg -> src/img/hero.webp  412.0K -> 118.3K (-71%)
skip     src/img/logo.png (WebP not smaller: 3.1K vs 2.4K, keep using the original)
skip     src/img/team.jpg (up to date: src/img/team.webp)
converted 1, skipped 2, failed 0, saved 293.7K of 412.0K
```

A `skip` other than "up to date" means there is no WebP for that image: keep
using the original. `--force` only bypasses the up-to-date check; it never
keeps a WebP that is not smaller.

Exit status: `0` success (skips included), `1` at least one file failed,
`2` usage or config error, `3` missing dependency.

### Responsive sets

One file per photo is either too big for a phone or blurry on a large screen.
`--set` builds the sizes a page needs and writes a manifest with the ready
attributes. Measure the slot from the rendered page, not from the design file.

```sh
webpopt --set 800 -o out hero.jpg                    # shown at most 800 px wide
webpopt --set 1440 --bleed -o out hero.jpg           # spans the viewport: adds 3840 px
webpopt --set 400x500 -o out team.jpg                # cropped into a 400 x 500 box (object-fit: cover)
webpopt --set 180 --kind logo -o out logo.png        # up to 3x, lossless when that is smaller
```

This writes `hero-480w.webp`, `hero-768w.webp`, `hero-800w.webp`, … and
`hero.manifest.json` with `srcset`, `sizes`, `src`, `width` and `height`:

```html
<img src="…/hero-1600w.webp" srcset="…" sizes="(max-width: 800px) 100vw, 800px" width="1600" height="900" alt="…">
```

- Widths: 480, 768, 1024, 1920 (`--widths`) up to twice the slot, plus the slot
  itself at 1x and 2x (3x for a logo). Never above the source: a source that is
  too small is reported as `small`.
- A photo that covers a fixed box is drawn as wide as max(box width, box height ×
  photo ratio). With `--set WxH` the widths and `sizes` follow that; with the box
  width alone a wide photo in a tall box looks blurry.
- `--max-bytes` (default 1 MB) is a hard limit: quality is lowered in steps, down
  to 60 (logo 70), then the image fails and nothing of it is written.
  `--warn-bytes` (default 250 KB) only warns, for photos from 1024 px up.
- `--sizes` replaces the calculated value, `--url-prefix` goes before each name.
- Sets are for images served outside the WordPress Media Library. WordPress
  builds its own sizes: import one good original there, made without `--set`.

### What it guarantees

- Originals are never modified, moved or deleted.
- A file is only converted if its content is really JPEG or PNG.
- An existing `.webp` that is newer than its source is left alone (`--force` overrides).
- A WebP that is not smaller than the source is discarded and reported as `skip`.
- Images are only ever made smaller, with the aspect ratio intact.
- JPEG EXIF orientation is baked into the pixels with a lossless `jpegtran`
  transform. If that is not possible without losing edge pixels, the image is
  skipped; nothing is ever trimmed.
- EXIF/XMP metadata (including GPS) is dropped by default; the ICC color profile is kept.
- A `.webp` that webpopt did not create is never overwritten (see below).

### Output names

The output keeps the source's name: `photo.jpg` → `photo.webp`. If that name is
not available — another source such as `photo.png` already owns it, or an
unrelated `photo.webp` is in the way — the next free name is used:
`photo-1.webp`, `photo-2.webp`, …

Each output directory gets a small text file, `.webpopt-names`, listing every
output and the source it belongs to:

```
photo.webp	photo.jpg
photo-1.webp	photo.png
```

This record is what keeps names stable: re-running, in any order and after
editing a source, always updates the same file and never creates extra copies.
Keep the file with the images and commit it. Within one run the first source
gets the plain name (directories are processed in sorted order). An existing
`<name>.webp` with no record is adopted only if it is not older than the
source (so it is not rewritten at that point); otherwise it is treated as
someone else's file and left alone.

Every file of a set is recorded (`set:` before the source). Two sources with the
same name cannot share a set in one directory: the second one fails.

The full behavior is specified in [CONTRACT.md](CONTRACT.md).

## Project configuration: `.webpopt.conf`

Put a `.webpopt.conf` in your project root to set preferences once, for both
you and any agent using the Skill. `webpopt` looks in the current directory and
then in each parent directory. See [examples/webpopt.conf](examples/webpopt.conf).

```ini
quality = 80
effort = 6
max_width = 1920
metadata = icc
output_dir = source-assets/webp   # relative to the config file; -o overrides
```

Precedence: command line > config file > built-in defaults. The file is parsed
as plain `key = value` lines and is never executed.

## WordPress / NativePress workflow

NativePress themes do not reference image files. An image is imported into the
WordPress Media Library as an attachment and the theme or template uses the
**attachment ID**. So `webpopt` is an asset-intake step: optimize, then import.

Recommended layout, with the originals and the mapping outside the theme:

```
<site>/
  .webpopt.conf              per-site preferences (webpopt --init creates it)
  source-assets/img/         originals (JPEG/PNG), never in the theme
  source-assets/webp/        converted .webp files and .webpopt-names
  wp-content/themes/<theme>/ theme code only: no images from this workflow
```

```sh
cd <site>
webpopt --init -w 1920 -o source-assets/webp      # once per site
webpopt -r source-assets/img                      # -> source-assets/webp/...
# then import the .webp files into the Media Library (wp media import, or the
# admin) and use the attachment ID in the theme/templates
```

`webpopt` prints a warning when a source or output path is inside
`wp-content/themes/`. `.webpopt-names` is written next to the outputs, so with
the layout above it stays in `source-assets/webp/`.

### Choosing max_width per site

WordPress generates its sub-sizes from the uploaded original, so the original
should be no wider than the largest size the site shows. Pick it per site (one
`.webpopt.conf` per site): about **1920** for full-width heroes, **1200** for
content images, **600-800** for product thumbnails. Check the registered sizes
in the theme (`add_image_size`) or with `wp media image-size`. The command-line
option `-w` always overrides the file. `webpopt` never upscales.

## Agent Skill

The Skill lives in [skills/webp-optimizer](skills/webp-optimizer) and is
self-contained: `SKILL.md` plus a bundled copy of the CLI in `scripts/`. It
follows the open Agent Skills layout, does not depend on any particular project
or framework, and tells the agent when optimization is appropriate (website
JPEG/PNG) and when it is not (SVG, GIF, icons, existing pipelines, …).

### Install the Skill

| Scope | Claude Code | Codex CLI / other agents |
| --- | --- | --- |
| Global (all projects) | `./install.sh --skill claude` → `~/.claude/skills/` | `./install.sh --skill codex` → `~/.codex/skills/`, or `--skill agents` → `~/.agents/skills/` |
| One project | `./install.sh --skill /path/to/project/.claude/skills` | `./install.sh --skill /path/to/project/.agents/skills` (or `.codex/skills`) |

Manual install is a plain copy: `cp -r skills/webp-optimizer <skills-dir>/`.
Skill directory locations differ between agents and versions; if yours is not
listed, check its documentation and pass the directory to `--skill`.

Checked for 0.1.1 with per-project installs: Claude Code 2.1 (`.claude/skills`)
and Codex CLI 0.169 (`.agents/skills`) both found the Skill and used it
unprompted for an "add these images to the page" task. Codex also lists
`~/.codex/skills`, `~/.agents/skills` and a project's `.codex/skills` as
skill directories.

### Encouraging automatic use

Agents decide on their own whether to load a Skill, based on its description.
**Automatic activation is not guaranteed.** To make it more likely, add a short
rule to the project instructions the agent always reads (`CLAUDE.md` for Claude
Code, `AGENTS.md` for Codex CLI and others). A ready-to-paste snippet is in
[examples/project-instructions.md](examples/project-instructions.md):

```markdown
## Images
When adding or replacing JPEG/PNG images used on web pages, use the
`webp-optimizer` skill to create WebP versions, then (WordPress/NativePress)
import them into the Media Library and use the attachment ID.
Preferences are in `.webpopt.conf`. Keep the original files.
```

You can always invoke it explicitly, e.g. "use the webp-optimizer skill on
`static/img/hero.jpg`" (or `/webp-optimizer` in Claude Code).

## Tests

```sh
tests/run.sh
```

Plain Bash, no framework. Needs `cwebp`, `webpinfo`, `dwebp` (all in
`libwebp-tools`), `jpegtran` and `file`. GitHub Actions runs ShellCheck and
this suite in a Fedora container on every push (the Arch/CachyOS port is checked by running the same suite locally).

## Uninstall

```sh
rm -f ~/.local/bin/webpopt
rm -rf ~/.claude/skills/webp-optimizer ~/.codex/skills/webp-optimizer ~/.agents/skills/webp-optimizer
# per-project copies, if any:  rm -rf <project>/.claude/skills/webp-optimizer
# optional, only if nothing else needs them:
sudo dnf remove libwebp-tools libjpeg-turbo-utils     # Fedora
sudo pacman -Rns libwebp-utils                         # Arch/CachyOS
```

`webpopt` keeps nothing outside your projects. Generated `.webp` files and the
`.webpopt-names` and `.webpopt.conf` files next to them are yours and are left alone.

## Limitations

- Input formats are JPEG and PNG only; animated PNG is skipped.
- A JPEG with an EXIF rotation whose size is not a multiple of its block size
  (8 or 16 px) cannot be rotated losslessly. It is skipped and the original
  stays in use; rotate it in an image editor first if you need a WebP.
- EXIF orientation stored inside a PNG is ignored.
- Output names depend on `.webpopt-names`. If that file is deleted, outputs
  older than their source are no longer recognized and get a new suffixed name
  on the next run (nothing is overwritten). A set then fails with "was not made
  by webpopt --set": delete the files of that set and run the command again.
- Renaming or moving a source leaves its old `.webp` and record behind.
- File names containing a tab or newline are rejected.
- A source whose WebP was discarded as not smaller is re-encoded and discarded
  again on every run.
- Files are processed one at a time (cwebp itself is multi-threaded).

## License

[MIT](LICENSE)
