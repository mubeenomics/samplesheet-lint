# Check catalog

This document is the specification of every check `samplesheet-lint` runs. Each
finding is one record in a sectioned table, the summary line tallies them, and
the tally decides the exit status. Severities follow logshuru's check-reporting
statuses: `ok`, `warn`, `fail`, `skip`, `section` (see
[logshuru's check reporting](https://github.com/mubeenomics/logshuru/blob/v2.3.0/docs/usage.md#check-reporting)).

```text
== Structure ==
  [ OK ] header delimiter: comma (CSV)
  [ OK ] header parsed: 3 columns (sample fastq_1 fastq_2)
  [ OK ] LF line endings, no quoted fields
  [ OK ] all 4 data rows have 3 fields

== Sample identifiers ==
  [ OK ] required column(s) present: sample, fastq_1, fastq_2
  [FAIL] 1 duplicate sample ID(s); first: 's1' (lines 2, 3)
  [ OK ] no empty sample IDs
  [WARN] 1 field(s) have leading or trailing whitespace; first: line 4 column 'sample'
  [WARN] 1 sample ID(s) outside [A-Za-z0-9][A-Za-z0-9._-]*; first: ' s2' (line 4)

...

== Summary ==
broken.csv preflight: 7 ok, 3 warnings, 5 failed; fixes applied: 0, skipped: 1
```

**Exit decision:** the summary's failed count owns the exit status (0 or 1).
`--strict` additionally promotes the warning count; its note goes to stderr so
the stdout table stays machine-parseable. Usage errors (S1) exit 2 before any
record exists.

## Structure (always runs)

| ID | Severity | Condition | Remediation |
| --- | --- | --- | --- |
| S1 | exit 2 | Sheet missing, unreadable, empty, or its first line blank | Fix the path or the file; this fails at argument time, before any logging |
| S2 | fail | A NUL byte anywhere in the sheet — a UTF-16 export is a NUL sheet, not a delimiter-less one | Re-export the sheet as plain text; line reads drop NUL silently |
| S2 | fail | Header mixes `,` and `\t`, or contains neither delimiter | Save the sheet as pure CSV or pure TSV; a single-column sheet is not a sheet |
| S2 | fail | CR-only (classic Mac) line endings: the whole sheet reads as one line | Convert the sheet to LF or CRLF |
| S2 | fail | A stray CR inside an otherwise LF-separated header | Remove the CR or convert the sheet to LF or CRLF |
| S3 | fail | Duplicate column name, or an empty column name | Rename the duplicate or fill the empty name |
| S4 | fail | A data row's field count differs from the header's | Fix the row; line numbers and both counts are in the message |
| S5 | warn | CRLF line endings (read as LF) | None needed; convert to LF if other tools complain |
| S5 | warn | UTF-8 BOM on line 1 (stripped before parsing) | None needed; re-save without a BOM if another tool chokes |
| S5 | fail | A CR without LF inside a data line | Convert to LF or CRLF; CR-terminated rows read as merged lines |
| S5 | fail | A `"` in a CSV field — quoted CSV cannot be split honestly | Convert the sheet to TSV (the message names the first quote's line); TSV quotes are literal and pass |

Records: `header delimiter: comma (CSV)` / `tab (TSV)`,
`header parsed: N columns (...)`, `header problems: ...`,
`UTF-8 BOM on line 1; stripped before parsing`,
`all N data rows have M fields`, `no data rows (header only)`.

**Stop rules:** an S2 failure emits `sheet not parsed further: ...` and nothing
downstream runs — no delimiter, a NUL byte, or a header line that cannot be
read honestly means no honest row. A row-level refusal (stray CR in a data
line, quoted CSV) emits `row checks skipped: ...`; only Structure runs.
Misaligned rows (S4) are skipped by every column check, so a short row's
shifted values never invent identifier or pair findings.

## Sample identifiers (both schemas)

| ID | Severity | Condition | Remediation |
| --- | --- | --- | --- |
| I1 | fail | Required ID column (default `sample`) absent from the header | Add the column; dependent checks do not run without it |
| I2 | fail | Two rows share a sample ID | Make IDs unique, or pass `--allow-duplicates` to downgrade this to a warning |
| I3 | fail | Empty or whitespace-only sample ID | Fill in the ID; empty cells are never counted as I2 duplicates |
| I4 | warn | Any field (header included) has leading/trailing whitespace | Trim it; whitespace silently renames columns and paths |
| I5 | warn | Sample ID outside `[A-Za-z0-9][A-Za-z0-9._-]*` | Optional: Nextflow tolerates more, so this warns rather than fails; the match runs under `LC_ALL=C` so a UTF-8 collation cannot widen the class |

## Read pairs (paired schema)

Runs when the effective schema is paired (`--schema paired`, or `auto` with
both `fastq_1` and `fastq_2` present).

| ID | Severity | Condition | Remediation |
| --- | --- | --- | --- |
| P1 | fail | A row has an empty `fastq_1` | Supply R1 for every row or drop the row |
| P2 | fail | A row has an empty `fastq_2` while other rows are populated | Fill it, or make the whole column empty for single-end data |
| P3 | fail | Nonempty `fastq_1`/`fastq_2` totals disagree | Align the columns; both counts are in the message |
| P4 | fail | The same value appears as both `fastq_1` and `fastq_2` in one row | Swap in the real R2 |
| P5 | fail | One FASTQ value is referenced by more than one row | Give each row its own files — the classic nf-core killer |
| P6 | fail | A wildcard cell expands to 0 or 2+ files, its expansion is also referenced by another row, or one row's two cells resolve to the same file | Fix the pattern or the duplicate reference |
| P7 | fail | A referenced file does not exist under the files root | Create it, fix the path, or pass `--no-files` |
| P8 | warn | Filename orientation disagrees (`_1`/`_2`, `R1`/`R2` markers) | Check for swapped R1/R2; only clear markers judge a row |

Records: `fastq_1 is populated in every row`,
`fastq_2 population is consistent across rows`,
`fastq_1 and fastq_2 counts agree (N each)`,
`no row repeats the same value in fastq_1 and fastq_2`,
`every FASTQ value is referenced by a single row`,
`all N wildcard cell(s) expand to a single file with no overlap`,
`all N referenced file(s) exist under ROOT`,
`R1/R2 filename orientation is consistent`.

**Gates:** `--no-files` replaces P6 and P7 with one
`file checks skipped: --no-files` record — the flag is for CI and sheets whose
files live on another machine, and it also skips the resolution-based
findings, which need the filesystem to judge. P5 counts *rows*, not cells: the
same file twice in one row is P4's finding.

## Generic (user-declared)

The `Generic` section appears only when `--require` or `--unique` is given, and
runs whatever the active schema is.

| ID | Severity | Condition | Remediation |
| --- | --- | --- | --- |
| G1 | fail | `--require COL`: a row's `COL` is empty, or `COL` is not in the header | Populate the column, or stop requiring it |
| G2 | fail | `--unique COL`: two rows share a `COL` value, or `COL` is not in the header | Deduplicate the values; empty cells are ignored, not deduplicated |

## Table rules

- **Caps:** every `first:` list shows at most three examples, then
  `, and K more`; the missing-file list caps at ten. The full lists are logged
  at `LOG_LEVEL=DEBUG`.
- **One record per category:** a sheet with twelve duplicate IDs gets one FAIL
  record, not twelve.
- **Sections render in catalog order** with a blank line between them; a final
  `Summary` section holds the tally line, separated from the last check
  section by that blank line.
