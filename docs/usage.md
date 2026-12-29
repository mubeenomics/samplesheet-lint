# Usage

```text
Usage: samplesheet-lint [options] SAMPLESHEET
  --schema NAME       Schema: auto (default), paired, generic
  --require COL       COL must be nonempty in every row (repeatable)
  --unique COL        COL values must be unique (repeatable)
  --allow-duplicates  Downgrade duplicate sample IDs from FAIL to WARN
  --strict            Treat warnings as failures
  --no-files          Skip file-existence and glob-expansion checks
  --files-root DIR    Base directory for relative paths (default: sheet directory)
  --json              Emit JSON Lines (shorthand for LOGSHURU_FORMAT=json)
  --version, -V       Print the version and exit
  --help, -h          Print this usage and exit
Exit: 0 clean (warnings pass unless --strict), 1 failed checks, 2 usage error.
```

`samplesheet-lint` validates a comma- or tab-separated sample sheet before a
pipeline runs it. The check table is the product: one record per finding, a
summary tally, and an exit status a wrapper can trust. The full catalog is in
[checks.md](checks.md).

## Options

| Option | Meaning |
| --- | --- |
| `--schema NAME` | `auto` (default), `paired`, or `generic`. See [schemas.md](schemas.md) |
| `--require COL` | Fail if any row leaves `COL` empty. Repeatable; runs in the Generic section |
| `--unique COL` | Fail if two rows share a `COL` value. Repeatable; empty cells are ignored |
| `--allow-duplicates` | Downgrade I2 duplicate sample IDs from FAIL to WARN |
| `--strict` | Warning-only findings also fail the run (exit 1) |
| `--no-files` | Skip P6 glob expansion and P7 existence checks with one skip record |
| `--files-root DIR` | Base directory for relative FASTQ paths (default: the sheet's directory) |
| `--json` | JSON Lines on stdout; shorthand for `LOGSHURU_FORMAT=json` |
| `--version` / `-V` | Print `samplesheet-lint VERSION` and exit 0 |
| `--help` / `-h` | Print usage and exit 0 |

Everything after `--` is a positional even when it starts with a dash, so a
sheet named `-draft.csv` still works: `samplesheet-lint --no-files -- -draft.csv`.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | All checks pass, or warning-only findings without `--strict` |
| 1 | One or more failed checks (the summary tally decides) |
| 2 | Usage errors: bad flags, unreadable/empty sheet, unparseable header |

S1-class problems (missing, unreadable, empty, or blank-first-line sheets) are
usage errors: plain `ERROR:` lines on stderr, exit 2, before any logging
exists.

## Environment

Every `LOGSHURU_*` setting applies unchanged, because the report layer is
logshuru:

| Setting | Use here |
| --- | --- |
| `LOGSHURU_FORMAT=json` | Same as `--json` |
| `LOGSHURU_FILE=path` | Duplicate the whole report (including the summary) to an audit file |
| `LOGSHURU_OUTPUT` / `LOGSHURU_SPLIT_LEVEL` | Route records (`split` sends warn/fail to stderr) |
| `LOG_LEVEL` | `DEBUG` adds the full finding lists behind the table's `first:` caps |
| `LOGSHURU_COLOR` | `never` for plain CI logs |

## JSON mode

```bash
samplesheet-lint --json samplesheet.csv
```

One JSON object per line: logshuru's standard record schema plus a `status`
field (`section`, `ok`, `warn`, `fail`, `skip`, `summary`). The last record is
the summary, and its message carries the tally:

```bash
samplesheet-lint --json samplesheet.csv | jq -s '.[-1].message'
# "samplesheet.csv preflight: 15 ok, 0 warnings, 0 failed; fixes applied: 0, skipped: 1"
```

Fail a CI step straight from the tally:

```bash
samplesheet-lint --json --strict samplesheet.csv > report.jsonl || {
    jq -r 'select(.status == "fail") | .message' report.jsonl
    exit 1
}
```

Exit-status recipes:

```bash
samplesheet-lint samplesheet.csv                  # gate: 0 = go
samplesheet-lint --strict samplesheet.csv         # gate: warnings fail too
samplesheet-lint --no-files samplesheet.csv       # gate without touching FASTQs
LOGSHURU_FILE=preflight.log samplesheet-lint samplesheet.csv   # audit copy
```

## Nextflow preflight

Run the linter as the first process of a workflow and fail fast with its exit
status:

```groovy
process PREFLIGHT {
    input:
    path samplesheet
    output:
    path 'preflight.jsonl'
    script:
    """
    samplesheet-lint --json --strict "${samplesheet}" > preflight.jsonl
    """
}
```

Or as a plain gate before `nextflow run`:

```bash
samplesheet-lint --strict samplesheet.csv || exit 1
nextflow run pipeline -params-file params.yml
```

`--files-root` re-roots relative paths when the sheet and the FASTQs live in
different directories:

```bash
samplesheet-lint --files-root /data/run42 sheets/samples.csv
```

## Schemas and user-declared checks

See [schemas.md](schemas.md) for the paired/generic column contracts and how
`auto` decides. `--require`/`--unique` add checks on top of either schema:

```bash
samplesheet-lint --require genome --unique lane samples.csv
```

The authoritative per-check behavior, severities, and remediations live in
[checks.md](checks.md).
