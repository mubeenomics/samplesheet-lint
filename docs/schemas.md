# Schemas

A schema names the columns the built-in checks require. `samplesheet-lint`
ships two; `--schema` picks one explicitly, and `auto` (the default) decides
from the header.

## paired

The paired-read contract for Illumina-style sheets:

| Column | Contract |
| --- | --- |
| `sample` | Required. Unique, nonempty sample identifier (I1–I5) |
| `fastq_1` | Required. R1 path, populated in every row (P1, P3) |
| `fastq_2` | Required. R2 path; population must agree with `fastq_1` (P2, P3) |

Column names are exact and case-sensitive. With the paired schema active, all
of P1–P8 run: pair completeness, cross-row file reuse, glob expansion, file
existence, and the R1/R2 filename-orientation heuristic.

```csv
sample,fastq_1,fastq_2
sampleA,sampleA_R1_001.fastq.gz,sampleA_R2_001.fastq.gz
sampleB,sampleB_R1_001.fastq.gz,sampleB_R2_001.fastq.gz
```

## generic

The generic schema requires only `sample` (I1–I5) and runs no pair checks.
Everything else you need from the sheet you declare yourself with
`--require` and `--unique`, which work under either schema:

```bash
samplesheet-lint --schema generic --require genome --unique lane sheet.tsv
```

## auto (the default)

`auto` reads the parsed header and picks `paired` exactly when **both**
`fastq_1` and `fastq_2` are present under their exact names; otherwise it
picks `generic`. No header probing beyond that — the decision is visible in
the report: a paired sheet shows the `Read pairs` section, a generic one does
not.

The choice never suppresses Structure or Sample identifiers: a sheet with one
fastq column but not the other fails I1 under `--schema paired` (both names
are required together), while `auto` treats it as generic and runs no pair
checks. Use `--schema paired` in CI when you want that half-pair to fail
loudly instead:

```bash
samplesheet-lint --schema paired --strict samples.csv
```

## The sample identifier column

Every schema requires the ID column `sample`. It is fixed in v1.0 (the
ecosystem's sheets all spell it that way); `--require`/`--unique` cover any
other column you need checked.

## Delimiters and shape

The sheet must be one consistent delimiter — all comma (CSV) or all tab (TSV)
— with the header on the first line and LF or CRLF line endings. Mixed or
single-column headers fail S2, and CR-only endings fail S2 because the sheet
reads as one line; quoted CSV fields fail S5 with a convert-to-TSV hint. See
[checks.md](checks.md#structure-always-runs) and [design.md](design.md) for
why.
