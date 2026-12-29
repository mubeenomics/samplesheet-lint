#!/usr/bin/env bats

# Structure checks: delimiter sniffing (S2), header problems (S3), row field
# counts (S4), and the byte-level refusals that stop the sheet — NUL bytes
# and CR in the header at S2, stray CR in data lines and quoted CSV at S5.

bats_require_minimum_version 1.5.0

# shellcheck source=test_helper.bash
source "$BATS_TEST_DIRNAME/test_helper.bash"

setup() {
	setup_lint
}

@test "a clean CSV reports the comma delimiter, header, and aligned rows" {
	run bash "$LINT" --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"== Structure =="* ]]
	[[ "$output" == *"[ OK ] header delimiter: comma (CSV)"* ]]
	[[ "$output" == *"[ OK ] header parsed: 3 columns (sample fastq_1 fastq_2)"* ]]
	[[ "$output" == *"[ OK ] LF line endings, no quoted fields"* ]]
	[[ "$output" == *"[ OK ] all 3 data rows have 3 fields"* ]]
}

@test "a clean TSV sniffs the tab delimiter" {
	run bash "$LINT" --no-files "$FIXTURES/clean.tsv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] header delimiter: tab (TSV)"* ]]
	[[ "$output" == *"[ OK ] all 2 data rows have 3 fields"* ]]
}

@test "a header mixing commas and tabs fails and stops the sheet" {
	run bash "$LINT" --no-files "$FIXTURES/ambiguous.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] header is ambiguous: it contains both comma and tab delimiters"* ]]
	[[ "$output" == *"[SKIP] sheet not parsed further: no single delimiter could be honored"* ]]
	[[ "$output" != *"Sample identifiers"* ]]
	[[ "$output" == *"ambiguous.csv preflight: 0 ok, 0 warnings, 1 failed"* ]]
}

@test "a header with no delimiter fails and stops the sheet" {
	printf 'sample\ns1\n' >"$BATS_TEST_TMPDIR/one-col.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/one-col.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] header contains no comma or tab delimiter"* ]]
	[[ "$output" == *"[SKIP] sheet not parsed further: no delimiter to split fields on"* ]]
}

@test "duplicate column names fail the header check" {
	printf 'sample,sample,fastq_1\ns1,s2,a.fq.gz\n' >"$BATS_TEST_TMPDIR/dup-cols.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/dup-cols.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] header problems: duplicate 'sample' (columns 1, 2)"* ]]
}

@test "an empty column name fails the header check" {
	printf 'sample,,fastq_1\ns1,x,a.fq.gz\n' >"$BATS_TEST_TMPDIR/empty-col.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/empty-col.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] header problems: empty name (column 2)"* ]]
}

@test "rows with the wrong field count fail S4 with line numbers" {
	printf 'sample,fastq_1,fastq_2\ns1,a.fq.gz,b.fq.gz\ns2,a.fq.gz\ns3,a.fq.gz,b.fq.gz,c.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/ragged.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/ragged.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 2 of 3 data rows have a field count other than 3; first: line 3 (2 fields), line 4 (4 fields)"* ]]
}

@test "a trailing delimiter still reads as an empty final field" {
	# Bash drops trailing empty fields under a non-whitespace IFS; the
	# splitter pads from the delimiter count so S4 sees three fields.
	printf 'sample,genome,lane\ns1,GRCh38,\n' >"$BATS_TEST_TMPDIR/trailing.csv"
	run bash "$LINT" --schema generic --no-files "$BATS_TEST_TMPDIR/trailing.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] all 1 data rows have 3 fields"* ]]
}

@test "CRLF line endings warn but pass" {
	printf 'sample,fastq_1,fastq_2\r\ns1,a.fq.gz,b.fq.gz\r\n' >"$BATS_TEST_TMPDIR/crlf.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/crlf.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[WARN] CRLF line endings in 2 line(s); read as LF"* ]]
	[[ "$output" == *"crlf.csv preflight: 14 ok, 1 warnings, 0 failed"* ]]
}

@test "quoted CSV is refused honestly with a remediation hint" {
	run bash "$LINT" --no-files "$FIXTURES/quoted.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] quoted fields are not supported; convert the sheet to TSV (first quote on line 2)"* ]]
	[[ "$output" == *"[SKIP] row checks skipped: quoted CSV cannot be split honestly"* ]]
	[[ "$output" != *"Sample identifiers"* ]]
	[[ "$output" == *"quoted.csv preflight: 2 ok, 0 warnings, 1 failed"* ]]
}

@test "a header-only sheet passes with an explicit no-data record" {
	printf 'sample,fastq_1,fastq_2\n' >"$BATS_TEST_TMPDIR/header-only.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/header-only.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] no data rows (header only)"* ]]
	[[ "$output" == *"[ OK ] all 0 sample IDs are unique"* ]]
}

@test "blank lines inside the sheet are not rows" {
	printf 'sample,fastq_1,fastq_2\ns1,a.fq.gz,b.fq.gz\n\n   \ns2,c.fq.gz,d.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/blank-lines.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/blank-lines.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] all 2 data rows have 3 fields"* ]]
	[[ "$output" == *"[ OK ] all 2 sample IDs are unique"* ]]
}

@test "checks that read columns skip rows that failed S4" {
	# The short row already failed S4; its shifted values must not invent
	# an empty-fastq_1 or duplicate-ID finding of their own.
	printf 'sample,fastq_1,fastq_2\ns1,a.fq.gz,b.fq.gz\ns2,a.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/short-row.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/short-row.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 of 2 data rows have a field count other than 3; first: line 3 (2 fields)"* ]]
	# Only the aligned row reaches the column checks: its ID counts, and
	# the short row's shifted values invent nothing.
	[[ "$output" == *"[ OK ] all 1 sample IDs are unique"* ]]
	[[ "$output" == *"[ OK ] fastq_1 is populated in every row"* ]]
}

@test "a UTF-8 BOM is stripped so the first column still matches" {
	# Excel exports carry a BOM; without stripping it the first field
	# reads as BOM+sample, I1 fails, and the table prints a clean
	# 'sample' header right above the contradiction.
	printf '\xEF\xBB\xBFsample,fastq_1,fastq_2\ns1,a.fq.gz,b.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/bom.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/bom.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[WARN] UTF-8 BOM on line 1; stripped before parsing"* ]]
	[[ "$output" == *"[ OK ] header parsed: 3 columns (sample fastq_1 fastq_2)"* ]]
	[[ "$output" == *"[ OK ] required column(s) present: sample, fastq_1, fastq_2"* ]]
}

@test "a raw quote in TSV data is an ordinary character" {
	# Quotes delimit fields only in CSV: a TSV split honors them
	# literally, so refusing would tell a TSV user to convert to TSV.
	printf 'sample\tfastq_1\tfastq_2\ns1\t"weird.fq.gz"\tb.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/quoted.tsv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/quoted.tsv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] header delimiter: tab (TSV)"* ]]
	[[ "$output" == *"[ OK ] all 1 data rows have 3 fields"* ]]
	[[ "$output" != *"[FAIL] quoted fields"* ]]
	[[ "$output" != *"[SKIP] row checks skipped"* ]]
}

@test "CR-only line endings refuse the sheet instead of misreading it" {
	# Classic-Mac endings read the whole file as one line: without the
	# refusal the sheet parses as header-only and can exit 0.
	printf 'sample,fastq_1,fastq_2\rs1,a.fq.gz,b.fq.gz\rs2,c.fq.gz,d.fq.gz\r' \
		>"$BATS_TEST_TMPDIR/cr-only.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/cr-only.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] CR-only line endings (classic Mac); convert the sheet to LF or CRLF"* ]]
	[[ "$output" == *"[SKIP] sheet not parsed further: the sheet reads as a single line"* ]]
	[[ "$output" != *"Sample identifiers"* ]]
	[[ "$output" == *"cr-only.csv preflight: 0 ok, 0 warnings, 1 failed"* ]]
}

@test "a CR inside a data line fails instead of merging rows" {
	printf 'sample,fastq_1,fastq_2\ns1,a.fq.gz,b.fq.gz\ns2,c.fq.gz\rs2b,d.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/cr-row.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/cr-row.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] CR line endings without LF in 1 data line(s); convert the sheet to LF or CRLF"* ]]
	[[ "$output" == *"[SKIP] row checks skipped: CR-terminated rows read as merged lines"* ]]
	[[ "$output" != *"Sample identifiers"* ]]
	[[ "$output" == *"cr-row.csv preflight: 2 ok, 0 warnings, 1 failed"* ]]
}

@test "a NUL byte fails with its line instead of vanishing" {
	# Bash read drops NUL silently: without the probe the checks would
	# validate the mutated value 'ab.fq.gz' and pass the sheet clean. The
	# refusal sits at S2, before the header parse can claim a header the
	# file does not have.
	printf 'sample,fastq_1,fastq_2\ns1,a\x00b.fq.gz,c.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/nul.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/nul.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] NUL byte on line 2; the sheet must be plain text"* ]]
	[[ "$output" == *"[SKIP] sheet not parsed further: line reads drop NUL bytes silently"* ]]
	[[ "$output" != *"header parsed"* ]]
	[[ "$output" != *"Sample identifiers"* ]]
	[[ "$output" == *"nul.csv preflight: 0 ok, 0 warnings, 1 failed"* ]]
}

@test "a UTF-16 sheet is refused as binary, not as delimiter-less" {
	# Excel's "Unicode" export is UTF-16: every second byte is NUL, and
	# the refusal must name the NUL, not the missing delimiter.
	printf '\xFF\xFEs\x00a\x00m\x00p\x00l\x00e\x00\n\x00' \
		>"$BATS_TEST_TMPDIR/utf16.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/utf16.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] NUL byte on line 1; the sheet must be plain text"* ]]
	[[ "$output" != *"no comma or tab delimiter"* ]]
	[[ "$output" == *"utf16.csv preflight: 0 ok, 0 warnings, 1 failed"* ]]
}

@test "a stray CR inside the header names the header, not the endings" {
	# An LF-separated sheet with one CR inside a header field is not
	# CR-only: the refusal must not claim the sheet reads as one line.
	printf 'sample\rX,fastq_1,fastq_2\ns1,a.fq.gz,b.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/stray-cr.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/stray-cr.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] stray CR inside the header (line 1); convert the sheet to LF or CRLF"* ]]
	[[ "$output" == *"[SKIP] sheet not parsed further: the header line contains a CR"* ]]
	[[ "$output" != *"classic Mac"* ]]
	[[ "$output" != *"Sample identifiers"* ]]
	[[ "$output" == *"stray-cr.csv preflight: 0 ok, 0 warnings, 1 failed"* ]]
}
