# Design

## Parsing honesty

A linter that misparses is worse than no linter: it blesses a sheet the
pipeline will choke on. So the parser does only what it can do honestly:

- **One delimiter, sniffed from the header.** A header mixing commas and tabs
  fails S2 instead of guessing; a single-column header is not a sheet. Once
  sniffed, the delimiter is fixed for the whole file.
- **No RFC 4180 CSV parser.** A quoted field means embedded delimiters, and
  splitting it with `IFS` would silently shift every later column. Any `"` in
  a CSV field fails S5 with the first quote's line number and a concrete
  remediation: *convert the sheet to TSV*. TSV's rule (a tab is a separator, a
  newline ends a row, a quote is data) is what `bash` can honor without a real
  parser, and it covers every sheet the nf-core/Nextflow ecosystem actually
  ships — which is why the quote check applies to CSV only.
- **Trailing empty fields are padded from the delimiter count.** Bash's
  `read` drops trailing empty fields under a non-whitespace IFS; without the
  pad, `s1,GRCh38,` would read as two fields and S4 would fail an honest row.
- **CRLF is tolerated, not normalized away silently.** A trailing `\r` breaks
  string comparisons downstream, so the read strips it *and* records a WARN —
  the sheet is usable, but you should know.
- **Bytes that cannot be read honestly stop the sheet.** A NUL byte vanishes
  in every `read`, so the checks would validate a mutated copy of the sheet:
  it refuses at S2, before the delimiter is sniffed — a header that cannot be
  read honestly is never mislabeled "no delimiter" (a UTF-16 sheet is a NUL
  sheet). A CR with no LF after it is a classic-Mac ending: in the header the
  whole sheet reads as one line and S2 refuses (a lone stray CR in an
  otherwise LF header gets its own message); inside a data line it merges
  rows, and S5 refuses.
- **A UTF-8 BOM is stripped and reported**, the way CRLF is: Excel exports
  carry one, the first column still reads as `sample`, and the WARN says the
  strip happened rather than hiding it.
- **Blank lines are not rows**, and misaligned rows (S4) are skipped by every
  column check: a short row's values are shifted, and reporting findings from
  shifted values would invent problems the sheet doesn't have.

## Severity philosophy

Each finding is a logshuru check status mapped onto a severity, following the
ecosystem's rule of thumb:

- **FAIL** when the pipeline would break or silently do the wrong thing:
  duplicate sample IDs, cross-row FASTQ reuse (P5), missing files, ragged
  rows, and sheets whose bytes cannot be read honestly (NUL, CR-only).
- **WARN** when a human should look but nothing is provably wrong: CRLF
  endings, a stripped UTF-8 BOM, whitespace at field edges, charset
  deviations Nextflow tolerates, a suspicious R1/R2 filename orientation.
- **SKIP** when a check was deliberately not run (`--no-files`) — never a
  silent omission; the table says so.

`--strict` promotes WARN to failure for CI. `--allow-duplicates` is the one
deliberate downgrade: some pipelines legitimately repeat sample IDs (lane
merges), so the default FAIL can be softened to a WARN rather than the check
being dropped.

## Exit-code contract

| Code | Meaning |
| --- | --- |
| 0 | The summary found no failures (warnings pass unless `--strict`) |
| 1 | The summary found at least one failure, or `--strict` saw warnings |
| 2 | Usage error, decided before any logging exists |

The summary tally — not individual records — owns the exit decision, exactly
like idat2vcf's dry-run preflight: `report_summary "$SHEET preflight"`
returns 1 iff the failed count is nonzero, and the script exits on that. This
keeps one source of truth for "did the sheet pass", so text and JSON modes,
audit-file copies, and the exit status can never disagree.

Findings per category are capped in the table (three examples, then
`; and K more`; ten missing files) because a broken sheet with 400 bad rows
should produce a readable report, not a wall. The uncapped lists are one
`LOG_LEVEL=DEBUG` away.

## Why vendored, single-file

- **The report layer is first-party.** `lib/logshuru/` is a byte-for-byte
  copy of logshuru v2.3.0 with `SHA256SUMS` and a provenance README — the
  idat2vcf layout. The script finds it beside a checkout first, then at
  `$HOME/.local/share/samplesheet-lint/logshuru/logshuru.sh`.
- **No runtime dependencies beyond Bash 4.2+.** A preflight tool runs before
  the environment is provisioned; `curl | bash`-installed Python or jq
  dependencies would be one broken venv away from not running at all. jq
  appears only in the *tests*, as an independent oracle for JSON mode.
- **Distribution is the script, its vendored report layer, and a checksum.**
  Release assets are `samplesheet-lint.sh`, `logshuru.sh` (the byte-for-byte
  vendored copy), and `SHA256SUMS`; the README's install block verifies both
  downloads before `install -m 755` puts the script in `~/.local/bin` and the
  vendored copy in `~/.local/share/samplesheet-lint/logshuru/`, the second
  path the script resolves.

## Report provenance

The table shape — `== Section ==` headers, `[ OK ]/[WARN]/[FAIL]` records, a
`<label>: N ok, N warnings, N failed` summary — is idat2vcf's dry-run preflight
table, implemented through logshuru's `report`/`report_summary` contract. The
ecosystem shares one report grammar so a reader who knows one tool's preflight
can read any of them.
