# Releasing samplesheet-lint

## Version and compatibility policy

Use semantic versions and tags of the form `vMAJOR.MINOR.PATCH`.

- Major: incompatible CLI, check-catalog, output, exit-status, or minimum Bash
  changes.
- Minor: backward-compatible checks, flags, and guard changes.
- Patch: backward-compatible bug fixes.

The current version is `1.0.0`. The version appears in three places that must
always agree:

1. `SAMPLESHEET_LINT_VERSION` in `samplesheet-lint.sh`.
2. The `--version` assertion in `tests/arguments.bats`.
3. The README install block's release URL and checksum.

There is no in-repo changelog file; the published release notes and the commit
history are the change record. Check-catalog changes belong in
[docs/checks.md](docs/checks.md) in the same commit as the behavior change.

The shipped artifacts are two Bash scripts plus a checksum —
`samplesheet-lint.sh`, its vendored `logshuru.sh`, and `SHA256SUMS` — so the
installed layout needs no checkout: no image, no container, no runtime
dependencies beyond Bash 4.2.

## Prepare

1. Review the complete changes since the previous tag and draft the release
   notes with the changed checks and prominent migration instructions.
2. Set the version in `samplesheet-lint.sh` and the `--version` assertion in
   `tests/arguments.bats` to the release version without `v`.
3. Run all checks in [CONTRIBUTING.md](CONTRIBUTING.md#running-all-checks):
   Bash syntax, ShellCheck, both shfmt passes, and the full Bats suite. The
   suite must be green under Bash 4.2, 4.4, and 5.2 — build them locally or
   confirm the hosted workflow passes for the release commit.
4. Review `git status`, the full diff, and recent history; commit the
   finalized release changes when authorized. Record the full 40-character
   commit SHA.

## Tag and publish

Only create/push tags or publish a GitHub release when explicitly requested.
Use an annotated version tag pointing at the verified release commit. Do not
move an existing release tag to different contents.

From that exact commit, produce the checksum assets:

```bash
stage=$(mktemp -d)
cp samplesheet-lint.sh lib/logshuru/logshuru.sh "$stage/"
(cd "$stage" && sha256sum samplesheet-lint.sh logshuru.sh > SHA256SUMS)
(cd "$stage" && sha256sum --check --strict SHA256SUMS)
bash samplesheet-lint.sh --version
```

Publish `samplesheet-lint.sh`, `logshuru.sh` (the vendored copy), and
`SHA256SUMS` as release assets using GitHub CLI (`gh release create` or `gh
release upload`). Release notes should contain:

- The version, full commit SHA, supported Bash minimum (4.2), and migration
  notes.
- The script's SHA-256 copied from `SHA256SUMS`.
- Links to the version-pinned script/checksum assets.
- Installation commands with the concrete checksum from `SHA256SUMS`.

Generate checksums after finalizing the version. Do not reuse a checksum from
a development snapshot or checksum a different working-tree copy.

## Update the README install pin

The README's install block pins the versioned release URLs and installs both
the script and the vendored logshuru copy. In the same release cycle:

1. Confirm the versioned URLs match the tag.
2. Confirm the block installs both files at the paths the script resolves:
   `~/.local/bin/samplesheet-lint` and
   `~/.local/share/samplesheet-lint/logshuru/logshuru.sh`.

Only then announce the release as installable and verified.

## Verify the published installation

1. Download `samplesheet-lint.sh`, `logshuru.sh`, and `SHA256SUMS` from that
   specific version's release assets into a clean temporary directory and
   verify with `sha256sum --check --strict SHA256SUMS`.
2. Run the installed tool: `--version` reports the release version, a clean
   sheet exits 0, and a broken one exits 1 with the expected tally.
3. Follow every documentation link in the release notes at the new tag; each
   target must resolve.
4. Confirm the hosted workflow passes for the tagged release commit.

For subsequent development, set the next planned version in the same commit
as the feature work that warrants it, updating the script, the test
assertion, and the README pin together so the tree never documents a version
it does not ship.
