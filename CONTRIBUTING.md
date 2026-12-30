# Contributing to samplesheet-lint

Contributions are welcome. See the [design decisions](docs/design.md) and the
[check catalog](docs/checks.md) before changing behavior. Run commands below
from the repository root.

## Development tools

| Tool | Requirement | Verified / CI version |
| --- | --- | --- |
| Bash | 4.2 or later | 4.2 / 4.4 / 5.2 matrix + macOS |
| Bats-core | 1.5.0 or later | 1.11.1 |
| jq | 1.6 or later | Runner-provided |
| ShellCheck | 0.11.0 or later | 0.11.0 |
| shfmt | Use the matching version for reproducible formatting | 3.10.0 |

These are development dependencies, not runtime dependencies: the tool itself
needs only Bash. jq supplies an independent JSON parser for the JSON-mode
tests; the tool never invokes jq, Python, or Node.js.

On Debian/Ubuntu, Bats, jq, and ShellCheck are available through the package
manager (for example, `sudo apt install bats jq shellcheck`). Check versions;
distribution packages may differ from the CI pins. Upstream installation
instructions:

- [Bats-core](https://bats-core.readthedocs.io/en/stable/installation.html)
- [ShellCheck](https://github.com/koalaman/shellcheck#installing)
- [shfmt 3.10.0 binaries](https://github.com/mvdan/sh/releases/tag/v3.10.0)

```bash
bats --version
jq --version
shellcheck --version
shfmt --version
```

## Running tests

```bash
for file in samplesheet-lint.sh tests/*.bash; do
    bash -n "$file"
done
bats tests
```

Tests point at the checkout's tool through `tests/test_helper.bash` and pin
the `LOGSHURU_*` settings they assert on, so expectations do not depend on the
environment launching Bats. Fixtures are static: tiny sheets plus a fake
FASTQ tree under `tests/fixtures/files/` for the file checks.

| Test file | Coverage |
| --- | --- |
| `tests/arguments.bats` | Flags, `--`, the exit-2 class (missing/empty/unparseable sheets), help, version |
| `tests/structure.bats` | Delimiter sniffing, header problems, row field counts, CRLF/quoting, stop rules, S4-row skipping |
| `tests/identifiers.bats` | I1-I5 including the `--allow-duplicates` downgrade and `--strict` promotion |
| `tests/pairs.bats` | P1-P8: empties, counts, cross-row reuse, globs, existence, `--files-root`, orientation |
| `tests/generic.bats` | `--require`/`--unique` behavior, missing columns, both flags together |
| `tests/reportage.bats` | Section order, summary label, tally accuracy, finding caps, `LOGSHURU_FILE` audit copies |
| `tests/json.bats` | `--json` record shape, status/severity mapping, framing, exit-status contract |
| `tests/examples.bats` | Both shipped example sheets with their documented findings |

## Static analysis

```bash
shellcheck samplesheet-lint.sh tests/*.bats tests/*.bash
```

[`.shellcheckrc`](.shellcheckrc) follows annotated external sources (the
vendored logshuru) with paths relative to the checked file. No diagnostic
exclusions apply to the tool itself.

## Formatting

Shell and Bats files use tabs (four-column display width), LF endings, a final
newline, and no trailing whitespace. [`.editorconfig`](.editorconfig) records
these settings. Other layout follows shfmt defaults.

Prose and comments use ASCII punctuation only: no em dashes (U+2014) or en
dashes (U+2013). Rework the sentence with commas, parentheses, semicolons, or
colons instead. CI rejects both characters.

Check without modifying files:

```bash
shfmt -ln bash -d samplesheet-lint.sh tests/*.bash
shfmt -ln bats -d tests/*.bats
```

Use explicit Bash/Bats modes so helpers and `@test` blocks parse correctly. To
apply:

```bash
shfmt -ln bash -w samplesheet-lint.sh tests/*.bash
shfmt -ln bats -w tests/*.bats
```

## Running all checks

With the tools installed, syntax/lint/format differences or failing tests
return nonzero:

```bash
set -e
for file in samplesheet-lint.sh tests/*.bash; do
    bash -n "$file"
done
shellcheck samplesheet-lint.sh tests/*.bats tests/*.bash
shfmt -ln bash -d samplesheet-lint.sh tests/*.bash
shfmt -ln bats -d tests/*.bats
em=$'\u2014' en=$'\u2013'
if grep -rIn -e "$em" -e "$en" --exclude-dir=.git .; then
    printf 'Em/en dashes found; rework with ASCII punctuation\n' >&2
    exit 1
fi
bats tests
```

Add new test files to the local and CI file lists. Keep documented commands
aligned with the workflow. Documentation-only edits need link/anchor,
command-example, and whitespace checks; a full rerun is needed when executable
code or its behavior changes.

## Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on push, pull
request, and manual dispatch. The Ubuntu 22.04 checks job runs the syntax,
ShellCheck, Bash/Bats formatting, typographic-dash, and Bats commands above as
separate steps.

Runtime jobs build Bash 4.2, 4.4, and 5.2 from pinned GNU archives and run
syntax checks plus the full suite; the 4.2 floor stays honest. The macOS job
runs the suite under Homebrew Bash with BSD `date` and `jq`.

All downloaded tools/source archives are checked against pinned SHA-256 hashes
before extraction or execution. Update version and checksum together after
reviewing the upstream artifact. Tests use `LC_ALL=C.UTF-8` and `TZ=UTC`.

Repository access is read-only, checkout credentials are not persisted, and
superseded runs on the same workflow/ref are cancelled. Workflow changes can
additionally be validated with
[actionlint](https://github.com/rhysd/actionlint).

## Compatibility and releases

Keep documented behavior and regression coverage aligned: a behavior change
means a catalog change in [docs/checks.md](docs/checks.md) and a test that
fails without the fix. Compatibility rules and publication procedures live in
[RELEASING.md](RELEASING.md).
