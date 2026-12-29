#!/usr/bin/env bats

# User-declared checks: --require (G1) and --unique (G2), their missing-column
# failures, and their interaction with either schema.

bats_require_minimum_version 1.5.0

# shellcheck source=test_helper.bash
source "$BATS_TEST_DIRNAME/test_helper.bash"

setup() {
	setup_lint
}

@test "--require passes when every row is populated" {
	printf 'sample,genome\nsA,GRCh38\nsB,GRCh38\n' >"$BATS_TEST_TMPDIR/req-ok.csv"
	run bash "$LINT" --require genome --no-files "$BATS_TEST_TMPDIR/req-ok.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"== Generic =="* ]]
	[[ "$output" == *"[ OK ] column 'genome' is populated in every row"* ]]
}

@test "--require fails with the offending line numbers" {
	printf 'sample,genome\nsA,GRCh38\nsB,\n' >"$BATS_TEST_TMPDIR/req-bad.csv"
	run bash "$LINT" --require genome --no-files "$BATS_TEST_TMPDIR/req-bad.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 row(s) have an empty 'genome'; first: line 3"* ]]
}

@test "--require on an absent column fails with a lookup error" {
	printf 'sample,genome\nsA,GRCh38\n' >"$BATS_TEST_TMPDIR/req-missing.csv"
	run bash "$LINT" --require library --no-files "$BATS_TEST_TMPDIR/req-missing.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] required column 'library' not found in header"* ]]
}

@test "--unique passes on distinct values" {
	printf 'sample,lane\nsA,L1\nsB,L2\n' >"$BATS_TEST_TMPDIR/uniq-ok.csv"
	run bash "$LINT" --unique lane --no-files "$BATS_TEST_TMPDIR/uniq-ok.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] column 'lane' has 2 unique value(s)"* ]]
}

@test "--unique fails on duplicates with their line numbers" {
	printf 'sample,lane\nsA,L1\nsB,L1\nsC,L1\n' >"$BATS_TEST_TMPDIR/uniq-bad.csv"
	run bash "$LINT" --unique lane --no-files "$BATS_TEST_TMPDIR/uniq-bad.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 duplicate value(s) in 'lane'; first: 'L1' (lines 2, 3, 4)"* ]]
}

@test "--unique on an absent column fails with a lookup error" {
	printf 'sample,genome\nsA,GRCh38\n' >"$BATS_TEST_TMPDIR/uniq-missing.csv"
	run bash "$LINT" --unique lane --no-files "$BATS_TEST_TMPDIR/uniq-missing.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] column 'lane' not found in header"* ]]
}

@test "--unique ignores empty cells instead of duplicating them" {
	printf 'sample,lane\nsA,L1\nsB,\nsC,\n' >"$BATS_TEST_TMPDIR/uniq-empty.csv"
	run bash "$LINT" --unique lane --no-files "$BATS_TEST_TMPDIR/uniq-empty.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] column 'lane' has 1 unique value(s)"* ]]
}

@test "both flags run in one Generic section" {
	printf 'sample,genome,lane\nsA,GRCh38,L1\nsB,,L1\n' >"$BATS_TEST_TMPDIR/both.csv"
	run bash "$LINT" --require genome --unique lane --no-files "$BATS_TEST_TMPDIR/both.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 row(s) have an empty 'genome'; first: line 3"* ]]
	[[ "$output" == *"[FAIL] 1 duplicate value(s) in 'lane'; first: 'L1' (lines 2, 3)"* ]]
}

@test "user-declared checks also run on a paired sheet" {
	run bash "$LINT" --require fastq_1 --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"== Read pairs =="* ]]
	[[ "$output" == *"[ OK ] column 'fastq_1' is populated in every row"* ]]
}

@test "no Generic section appears without flags" {
	run bash "$LINT" --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	[[ "$output" != *"Generic"* ]]
}
