#!/usr/bin/env bats

# The report as a product: section order, the summary line and its label, the
# tally that owns the exit status, finding caps that keep a broken sheet from
# flooding the table, and audit copies through LOGSHURU_FILE.

bats_require_minimum_version 1.5.0

# shellcheck source=test_helper.bash
source "$BATS_TEST_DIRNAME/test_helper.bash"

setup() {
	setup_lint
}

@test "sections render in catalog order with a blank line between them" {
	run bash "$LINT" --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	local -a lines
	mapfile -t lines <<<"$output"
	[ "${lines[0]}" = "" ]
	[ "${lines[1]}" = "== Structure ==" ]
	local idx_ident idx_pairs
	idx_ident=$(grep -n '^== Sample identifiers ==$' <<<"$output" | cut -d: -f1)
	idx_pairs=$(grep -n '^== Read pairs ==$' <<<"$output" | cut -d: -f1)
	[ -n "$idx_ident" ]
	[ -n "$idx_pairs" ]
	[ "$idx_ident" -lt "$idx_pairs" ]
}

@test "the summary line uses the sheet basename as its label" {
	run bash "$LINT" --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *$'\n'"clean.csv preflight: 15 ok, 0 warnings, 0 failed; fixes applied: 0, skipped: 1" ]]
}

@test "the tally counts every record class exactly" {
	run bash "$LINT" --no-files "$FIXTURES/broken.csv"
	[ "$status" -eq 1 ]
	# S2/S3/S5/S4 + I1/I3 + P2 = 7 ok; I4/I5/P8 warnings; I2/P1/P3/P4/P5
	# failures; the --no-files skip.
	[[ "$output" == *"broken.csv preflight: 7 ok, 3 warnings, 5 failed; fixes applied: 0, skipped: 1"* ]]
}

@test "warnings alone keep exit 0 unless --strict decides otherwise" {
	printf 'sample,fastq_1,fastq_2\r\ns1,a.fq.gz,b.fq.gz\r\n' >"$BATS_TEST_TMPDIR/warn.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/warn.csv"
	[ "$status" -eq 0 ]

	run --separate-stderr bash "$LINT" --strict --no-files "$BATS_TEST_TMPDIR/warn.csv"
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"strict mode: 1 warning(s) treated as failure"* ]]
}

@test "a flood of duplicates is capped to three examples plus a count" {
	{
		printf 'sample,genome\n'
		for ((n = 1; n <= 12; n++)); do
			printf 'dup%s,GRCh38\n' "$n"
			printf 'dup%s,GRCh38\n' "$n"
		done
	} >"$BATS_TEST_TMPDIR/flood.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/flood.csv"
	[ "$status" -eq 1 ]
	# One record for the category: exactly one FAIL line, not twelve.
	[[ "$output" == *"[FAIL] 12 duplicate sample ID(s); first: 'dup1' (lines 2, 3); 'dup2' (lines 4, 5); 'dup3' (lines 6, 7), and 9 more"* ]]
	[ "$(grep -c 'duplicate sample ID' <<<"$output")" -eq 1 ]
}

@test "more than ten missing files cap the name list" {
	{
		printf 'sample,fastq_1,fastq_2\n'
		for ((n = 1; n <= 12; n++)); do
			printf 's%s,missing_%s_R1.fq.gz,missing_%s_R2.fq.gz\n' "$n" "$n" "$n"
		done
	} >"$BATS_TEST_TMPDIR/many-missing.csv"
	run bash "$LINT" "$BATS_TEST_TMPDIR/many-missing.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 24 referenced file(s) missing under"* ]]
	[[ "$output" == *", and 14 more"* ]]
	[ "$(grep -c 'missing under' <<<"$output")" -eq 1 ]
}

@test "records duplicate to the audit file through LOGSHURU_FILE" {
	local audit="$BATS_TEST_TMPDIR/audit.log"
	run env LOGSHURU_FILE="$audit" bash "$LINT" --no-files "$FIXTURES/broken.csv"
	[ "$status" -eq 1 ]
	[ -s "$audit" ]
	grep -q 'broken.csv preflight: 7 ok, 3 warnings, 5 failed' "$audit"
	grep -q '\[FAIL\]' "$audit"
}

@test "the report is written to stdout, not stderr" {
	run --separate-stderr bash "$LINT" --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] header delimiter: comma (CSV)"* ]]
	[[ "$stderr" == "" ]]
}

@test "LOGSHURU_OUTPUT=split routes warnings and failures to stderr" {
	# INFO-level records (sections, oks, skip, summary) stay on stdout;
	# WARNING and ERROR records move to stderr at the default split level.
	run --separate-stderr env LOGSHURU_OUTPUT=split \
		bash "$LINT" --no-files "$FIXTURES/broken.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"== Structure =="* ]]
	[[ "$output" == *"[ OK ] header delimiter: comma (CSV)"* ]]
	[[ "$output" == *"broken.csv preflight: 7 ok, 3 warnings, 5 failed"* ]]
	[[ "$output" != *"[FAIL]"* ]]
	[[ "$output" != *"[WARN]"* ]]
	[[ "$stderr" == *"[WARN] 1 field(s) have leading or trailing whitespace; first: line 4 column 'sample'"* ]]
	[[ "$stderr" == *"[FAIL] 1 duplicate sample ID(s); first: 's1' (lines 2, 3)"* ]]
	[[ "$stderr" != *"[ OK ]"* ]]
}
