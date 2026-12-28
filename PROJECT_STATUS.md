# Project Status

**Version:** 0.3.0 (2026-12-28). 0.2.0 was never released on its own; 0.3.0 contains it.

## Releases

- **0.3.0** — responsive sets (`--set`): several widths per image, manifest with
  `srcset`, `sizes`, width and height, sizes for cropped photos, byte limits,
  logo mode; NativePress' `np-images` runs on it.
- **0.2.0** (not released separately) — WordPress/NativePress workflow:
  Media Library import guidance, config key `output_dir`, `--init`, theme-path
  warning, per-site `max_width` guidance; Arch/CachyOS support.
- **0.1.1** — EXIF rotation is lossless-only (images that cannot be rotated
  without losing pixels are skipped, never trimmed); name clashes get
  `-1`, `-2`, … suffixes recorded in `.webpopt-names`; unrelated `.webp`
  files are never overwritten; clearer skip messages; larger regression
  suite; ShellCheck and GitHub Actions CI.
- **0.1.0** — first release: CLI, Agent Skill, installer, tests, docs.

## CachyOS port (branch `cachyos`, 2026-11-24)

`install.sh` detects `pacman` (packages `libwebp-utils`, `libjpeg-turbo`, `file`) next to `dnf`;
error messages and README name both. CLI behavior is unchanged (still 0.1.1). `tests/run.sh`:
109 passed, 0 failed on CachyOS. Global skill installs (`--skill claude`, `--skill agents`) done
and checked with a smoke test; automatic invocation in a real session not tested.

## Skill integration checks (0.1.1)

Test: a throwaway project with the Skill installed per project and the task
"Add img/hero.jpg as the hero image and img/icon.png as a small icon to
index.html" (the Skill is not mentioned). One run per agent.

- Claude Code 2.1.325 (`.claude/skills`): Skill listed at start-up and invoked
  on its own; hero converted, icon kept as PNG after the "not smaller" skip.
- Codex CLI 0.169.0 (`.agents/skills`): Skill listed, read and used on its
  own, with the same result. Codex's skill roots also include
  `~/.codex/skills`, `~/.agents/skills` and a project's `.codex/skills`.
- Not tested: global installs (`--skill claude|codex|agents`) end to end.
  Automatic invocation remains the agent's decision and is not guaranteed.

## Resume from a fresh clone

```sh
git clone https://github.com/yassermaina/webpopt && cd webpopt
sudo dnf install libwebp-tools libjpeg-turbo-utils file ShellCheck
tests/run.sh
```

Publishing needs the GitHub CLI authenticated as the repository owner
(`gh auth login`). Nothing else is machine-specific.

## Known limitations

See "Limitations" in `README.md`.

## Ideas, not commitments

- Parallel batch processing (`-j`).
- Pixel-exact rotation for JPEGs whose size is not a multiple of the block size.
- A `--prune` mode to drop records and outputs of deleted sources.
