#!/usr/bin/env bats

# Structure checks: delimiter sniffing (S2), header problems (S3), row field
# counts (S4), and line endings/quoting (S5), plus the two refusal paths that
# stop the sheet from being parsed at all.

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
