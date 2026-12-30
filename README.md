# samplesheet-lint

[![CI](https://github.com/mubeenomics/samplesheet-lint/actions/workflows/ci.yml/badge.svg)](https://github.com/mubeenomics/samplesheet-lint/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/mubeenomics/samplesheet-lint)](https://github.com/mubeenomics/samplesheet-lint/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Validate a CSV/TSV sample sheet before any pipeline runs it. One readable
status table, one summary tally, one trustworthy exit code: catch duplicate
sample IDs, ragged rows, swapped or missing FASTQs, and broken globs in the
first second — not three hours into a workflow.

## Features

- **Structure checks**: delimiter sniffing, header problems, row field
  counts, CRLF/quoting, with honest stop rules when a sheet cannot be split.
- **Sample identifiers**: required column, duplicate IDs
  (`--allow-duplicates` to downgrade), empty IDs, edge whitespace, charset
  warnings.
- **Read pairs**: empty/mismatched R1/R2, the same file on both sides, the
  nf-core killer (one FASTQ referenced by two rows), glob expansion and
  overlap, file existence, R1/R2 filename-orientation heuristics.
- **User-declared checks**: `--require COL` / `--unique COL` on any schema.
- **Auto-detecting schemas**: paired when `fastq_1` + `fastq_2` are present,
  generic otherwise; force one with `--schema`.
- **Report grammar from the ecosystem**: `== Section ==` tables via a vendored
  [logshuru](https://github.com/mubeenomics/logshuru) v2.3.0, JSON Lines with
  `--json`, audit copies with `LOGSHURU_FILE`.
- **CI-grade exit codes**: 0 clean (warnings pass), 1 failed checks, 2 usage
  error — `--strict` promotes warnings.

## Requirements

**Bash 4.2+** (tested on 4.2, 4.4, and 5.2 in CI, plus macOS). JSON mode's
timestamps use logshuru's GNU-compatible `date` requirement; on macOS install
`brew install bash coreutils` and `gdate` is picked up automatically. No
other runtime dependencies.

## Install

Download and verify the versioned release before installing: the script in
your user-local bin directory, its vendored logshuru copy in the data
directory. Run this block in Bash:

```bash
(
    set -euo pipefail
    download_dir=$(mktemp -d)
    trap 'rm -rf -- "$download_dir"' EXIT
    release=https://github.com/mubeenomics/samplesheet-lint/releases/download/v1.0.0
    for asset in samplesheet-lint.sh logshuru.sh SHA256SUMS; do
        curl --fail --silent --show-error --location \
            "$release/$asset" --output "$download_dir/$asset"
    done
    cd "$download_dir"
    sha256sum --check --strict SHA256SUMS
    mkdir -p "$HOME/.local/bin" "$HOME/.local/share/samplesheet-lint/logshuru"
    install -m 755 samplesheet-lint.sh "$HOME/.local/bin/samplesheet-lint"
    install -m 755 logshuru.sh \
        "$HOME/.local/share/samplesheet-lint/logshuru/logshuru.sh"
)
```

On macOS, replace `sha256sum --check --strict` with `shasum -a 256 --check
--strict`. Add `$HOME/.local/bin` to PATH. To run from a checkout instead,
clone the repository — the report layer is vendored in `lib/logshuru/` and no
installation is needed:

```bash
git clone https://github.com/mubeenomics/samplesheet-lint.git
cd samplesheet-lint && ./samplesheet-lint.sh --help
```

## Quick start

```bash
samplesheet-lint samplesheet.csv                  # the check table
samplesheet-lint --strict samplesheet.csv         # warnings fail too
samplesheet-lint --no-files samplesheet.csv       # skip FASTQ file checks
samplesheet-lint --json samplesheet.csv           # JSON Lines for tooling
samplesheet-lint --require genome --unique lane samplesheet.csv
```

A clean sheet exits 0:

```text
== Structure ==
  [ OK ] header delimiter: comma (CSV)
  [ OK ] header parsed: 3 columns (sample fastq_1 fastq_2)
  [ OK ] LF line endings, no quoted fields
  [ OK ] all 3 data rows have 3 fields
...
== Summary ==
samplesheet.csv preflight: 15 ok, 0 warnings, 0 failed; fixes applied: 0, skipped: 1
```

A broken sheet fails with one record per finding and exit 1:

```text
== Sample identifiers ==
  [FAIL] 1 duplicate sample ID(s); first: 'sampleA' (lines 2, 3)
== Read pairs ==
  [FAIL] 1 row(s) have an empty fastq_2 while other rows are populated; first: line 4
  [FAIL] fastq_1 has 4 populated cell(s) but fastq_2 has 3
  [FAIL] 1 FASTQ value(s) referenced by more than one row; first: 'sampleB_R1_001.fastq.gz' (lines 3, 4)

== Summary ==
paired-broken.csv preflight: 11 ok, 0 warnings, 4 failed; fixes applied: 0, skipped: 1
```

Run both shipped examples (they use illustrative file names, hence
`--no-files`):

```bash
samplesheet-lint --no-files examples/paired-ok.csv      # exit 0
samplesheet-lint --no-files examples/paired-broken.csv  # exit 1
```

## Check catalog at a glance

| Section | Checks | Examples of what fails |
| --- | --- | --- |
| Structure | S1–S5 | Mixed delimiters, duplicate columns, ragged rows, corrupt bytes (BOM, NUL, CR), quoted CSV |
| Sample identifiers | I1–I5 | Missing `sample`, duplicate/empty IDs, whitespace, charset |
| Read pairs | P1–P8 | Empty R1/R2, count mismatch, shared FASTQs, bad globs, missing files |
| Generic | G1–G2 | `--require` empty cells, `--unique` duplicate values |

The authoritative per-check conditions, severities, and remediations live in
[docs/checks.md](docs/checks.md).

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | All checks pass, or warning-only findings without `--strict` |
| 1 | One or more failed checks (the summary tally decides) |
| 2 | Usage errors: bad flags, unreadable/empty sheet, unparseable header |

## Documentation

- [Usage](docs/usage.md): CLI, exit codes, environment, JSON recipes, Nextflow preflight integration.
- [Checks](docs/checks.md): the authoritative check catalog — IDs, severities, remediations.
- [Schemas](docs/schemas.md): paired/generic column contracts and auto-detection.
- [Design](docs/design.md): parsing honesty, severity philosophy, the exit contract.
- [Examples](examples/README.md): a clean sheet and a broken one with their documented findings.
- [Contributing](CONTRIBUTING.md): development tools, tests, formatting, and CI.
- [Release procedure](RELEASING.md): versioning, tagging, and publishing releases.

## Support

Report bugs or ask questions at
[github.com/mubeenomics/samplesheet-lint/issues](https://github.com/mubeenomics/samplesheet-lint/issues).
Include the output of `samplesheet-lint --version`, `bash --version`, and a
minimal sheet that reproduces the problem.

## Contributing

Contributions are welcome. Before opening a pull request, read
[CONTRIBUTING.md](CONTRIBUTING.md) for development tools, tests, formatting,
and CI. A behavior change means a catalog change in
[docs/checks.md](docs/checks.md) and a test that fails without the fix.

## License

Released under the [MIT License](LICENSE), copyright Mohammed Mubeen Shaikh.
