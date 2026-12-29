#!/usr/bin/env bats

# Sample identifier checks: required column presence (I1), duplicate IDs (I2)
# with the --allow-duplicates downgrade, empty IDs (I3), edge whitespace (I4),
# and the safe-charset warning (I5).

bats_require_minimum_version 1.5.0

# shellcheck source=test_helper.bash
source "$BATS_TEST_DIRNAME/test_helper.bash"

setup() {
	setup_lint
}

@test "a clean sheet passes every identifier check" {
	run bash "$LINT" --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] required column(s) present: sample, fastq_1, fastq_2"* ]]
	[[ "$output" == *"[ OK ] all 3 sample IDs are unique"* ]]
	[[ "$output" == *"[ OK ] no empty sample IDs"* ]]
	[[ "$output" == *"[ OK ] no leading or trailing whitespace"* ]]
	[[ "$output" == *"[ OK ] all sample IDs match [A-Za-z0-9][A-Za-z0-9._-]*"* ]]
}

@test "a missing sample column fails I1 and the dependent checks do not run" {
	printf 'fastq_1,fastq_2\na.fq.gz,b.fq.gz\n' >"$BATS_TEST_TMPDIR/no-id.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/no-id.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] required column(s) missing: sample"* ]]
	[[ "$output" != *"sample IDs are unique"* ]]
	[[ "$output" != *"no empty sample IDs"* ]]
}

@test "a paired schema missing both fastq columns names them in I1" {
	printf 'sample,genome\ns1,GRCh38\n' >"$BATS_TEST_TMPDIR/no-fastq.csv"
	run bash "$LINT" --schema paired --no-files "$BATS_TEST_TMPDIR/no-fastq.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] required column(s) missing: fastq_1, fastq_2"* ]]
	[[ "$output" != *"Read pairs"* ]]
}

@test "duplicate sample IDs fail with their line numbers" {
	printf 'sample,genome\nsA,GRCh38\nsB,GRCh38\nsA,GRCh38\n' >"$BATS_TEST_TMPDIR/dupes.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/dupes.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 duplicate sample ID(s); first: 'sA' (lines 2, 4)"* ]]
}

@test "--allow-duplicates downgrades duplicates to a warning" {
	printf 'sample,genome\nsA,GRCh38\nsA,GRCh38\n' >"$BATS_TEST_TMPDIR/dupes.csv"
	run bash "$LINT" --allow-duplicates --no-files "$BATS_TEST_TMPDIR/dupes.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[WARN] 1 duplicate sample ID(s); first: 'sA' (lines 2, 3)"* ]]
	[[ "$output" == *"dupes.csv preflight: 8 ok, 1 warnings, 0 failed"* ]]
}

@test "the same duplicate downgrades still fails under --strict" {
	printf 'sample,genome\nsA,GRCh38\nsA,GRCh38\n' >"$BATS_TEST_TMPDIR/dupes.csv"
	run --separate-stderr bash "$LINT" --allow-duplicates --strict --no-files \
		"$BATS_TEST_TMPDIR/dupes.csv"
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"strict mode: 1 warning(s) treated as failure"* ]]
}

@test "empty and whitespace-only IDs fail I3" {
	printf 'sample,genome\nsA,GRCh38\n ,GRCh38\n,GRCh38\n' >"$BATS_TEST_TMPDIR/empty-id.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/empty-id.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 2 row(s) have an empty sample ID; first: line 3, line 4"* ]]
	# Empty IDs are I3's finding, never I2's duplicates of each other.
	[[ "$output" != *"duplicate sample ID"* ]]
}

@test "edge whitespace in any field warns as I4" {
	printf 'sample,fastq_1,fastq_2\n sA ,a.fq.gz,b.fq.gz\n' >"$BATS_TEST_TMPDIR/ws.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/ws.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[WARN] 1 field(s) have leading or trailing whitespace; first: line 2 column 'sample'"* ]]
}

@test "whitespace in a header column name warns and fails the lookup" {
	printf ' sample,fastq_1,fastq_2\nsA,a.fq.gz,b.fq.gz\n' >"$BATS_TEST_TMPDIR/ws-header.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/ws-header.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[WARN] 1 field(s) have leading or trailing whitespace; first: line 1 column ' sample'"* ]]
	[[ "$output" == *"[FAIL] required column(s) missing: sample"* ]]
}

@test "IDs outside the safe charset warn as I5" {
	printf 'sample,genome\nsample 1,GRCh38\nsA,GRCh38\n' >"$BATS_TEST_TMPDIR/unsafe.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/unsafe.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[WARN] 1 sample ID(s) outside [A-Za-z0-9][A-Za-z0-9._-]*; first: 'sample 1' (line 2)"* ]]
}

@test "a generic sheet requires only the sample column" {
	printf 'sample,genome\nsA,GRCh38\nsB,GRCh38\n' >"$BATS_TEST_TMPDIR/generic-ok.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/generic-ok.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] required column(s) present: sample"* ]]
	[[ "$output" != *"Read pairs"* ]]
}

@test "sample IDs are judged as ASCII regardless of locale" {
	# Bracket ranges follow the collation: en_US.UTF-8's [A-Za-z0-9]
	# accepts 'café', which would make this sheet pass on a UTF-8
	# desktop and warn in CI. The check runs under LC_ALL=C.
	printf 'sample,fastq_1,fastq_2\ncaf\xc3\xa9,a.fq.gz,b.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/utf8-id.csv"
	run env LC_ALL=en_US.UTF-8 bash "$LINT" --no-files "$BATS_TEST_TMPDIR/utf8-id.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[WARN] 1 sample ID(s) outside [A-Za-z0-9][A-Za-z0-9._-]*; first: 'café' (line 2)"* ]]
	[[ "$output" != *"all 1 sample IDs match"* ]]
}
