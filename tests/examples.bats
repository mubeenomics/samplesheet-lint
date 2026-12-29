#!/usr/bin/env bats

# The shipped example sheets run as documented in examples/README.md.

bats_require_minimum_version 1.5.0

# shellcheck source=test_helper.bash
source "$BATS_TEST_DIRNAME/test_helper.bash"

setup() {
	setup_lint
}

@test "paired-ok.csv passes clean" {
	run bash "$LINT" --no-files "$BATS_TEST_DIRNAME/../examples/paired-ok.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"paired-ok.csv preflight: 15 ok, 0 warnings, 0 failed; fixes applied: 0, skipped: 1"* ]]
}

@test "paired-broken.csv reports exactly its four documented findings" {
	run bash "$LINT" --no-files "$BATS_TEST_DIRNAME/../examples/paired-broken.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 duplicate sample ID(s); first: 'sampleA' (lines 2, 3)"* ]]
	[[ "$output" == *"[FAIL] 1 row(s) have an empty fastq_2 while other rows are populated; first: line 4"* ]]
	[[ "$output" == *"[FAIL] fastq_1 has 4 populated cell(s) but fastq_2 has 3"* ]]
	[[ "$output" == *"[FAIL] 1 FASTQ value(s) referenced by more than one row; first: 'sampleB_R1_001.fastq.gz' (lines 3, 4)"* ]]
	[[ "$output" == *"paired-broken.csv preflight: 11 ok, 0 warnings, 4 failed; fixes applied: 0, skipped: 1"* ]]
}
