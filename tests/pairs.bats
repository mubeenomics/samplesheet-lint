#!/usr/bin/env bats

# Read-pair checks for the paired schema: empty R1/R2 cells (P1/P2), count
# mismatches (P3), same file on both sides (P4), cross-row duplicate values
# (P5), glob expansion and overlap (P6), file existence (P7), and the
# orientation heuristic (P8). The fake FASTQ tree lives in fixtures/files.

bats_require_minimum_version 1.5.0

# shellcheck source=test_helper.bash
source "$BATS_TEST_DIRNAME/test_helper.bash"

setup() {
	setup_lint
}

@test "an empty fastq_1 fails P1" {
	printf 'sample,fastq_1,fastq_2\ns1,a_R1.fq.gz,a_R2.fq.gz\ns2,,b_R2.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/empty-r1.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/empty-r1.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 row(s) have an empty fastq_1; first: line 3"* ]]
}

@test "an empty fastq_2 among populated rows fails P2" {
	printf 'sample,fastq_1,fastq_2\ns1,a_R1.fq.gz,a_R2.fq.gz\ns2,b_R1.fq.gz,\n' \
		>"$BATS_TEST_TMPDIR/mixed-r2.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/mixed-r2.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 row(s) have an empty fastq_2 while other rows are populated; first: line 3"* ]]
}

@test "an all-empty fastq_2 column fails P3's count agreement" {
	printf 'sample,fastq_1,fastq_2\ns1,a_R1.fq.gz,\ns2,b_R1.fq.gz,\n' \
		>"$BATS_TEST_TMPDIR/single-end.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/single-end.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[ OK ] fastq_2 population is consistent across rows"* ]]
	[[ "$output" == *"[FAIL] fastq_1 has 2 populated cell(s) but fastq_2 has 0"* ]]
}

@test "the same file on both sides of a row fails P4 only" {
	printf 'sample,fastq_1,fastq_2\ns1,a_R1_001.fastq.gz,a_R1_001.fastq.gz\n' \
		>"$BATS_TEST_TMPDIR/p4.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/p4.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 row(s) repeat the same value in fastq_1 and fastq_2; first: line 2 ('a_R1_001.fastq.gz')"* ]]
	# One row twice is P4's finding; P5 counts rows, not cells.
	[[ "$output" == *"[ OK ] every FASTQ value is referenced by a single row"* ]]
}

@test "one value across two rows fails P5" {
	printf 'sample,fastq_1,fastq_2\ns1,shared_R1.fq.gz,a_R2.fq.gz\ns2,shared_R1.fq.gz,b_R2.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/p5.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/p5.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 FASTQ value(s) referenced by more than one row; first: 'shared_R1.fq.gz' (lines 2, 3)"* ]]
}

@test "a glob matching two files fails P6" {
	run bash "$LINT" "$FIXTURES/files/glob_multi.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 wildcard cell(s) do not expand to exactly one file; first: line 2 fastq_1 'lane_*.fastq.gz' matched 2 file(s)"* ]]
}

@test "a glob matching nothing fails P6" {
	run bash "$LINT" "$FIXTURES/files/glob_zero.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"'absent_*.fastq.gz' matched 0 file(s)"* ]]
}

@test "a glob whose expansion is also referenced by another row fails P6" {
	run bash "$LINT" "$FIXTURES/files/glob_overlap.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 file(s) matched by more than one row"* ]]
	[[ "$output" == *"lane_1.fastq.gz (lines 2, 3)"* ]]
}

@test "a glob expanding to exactly one unreferenced file passes P6" {
	run bash "$LINT" "$FIXTURES/files/glob_exact.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] all 1 wildcard cell(s) expand to a single file with no overlap"* ]]
}

@test "every referenced file existing passes P7" {
	run bash "$LINT" "$FIXTURES/files/exist_ok.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] all 4 referenced file(s) exist under"* ]]
	[[ "$output" != *"missing"* ]]
}

@test "a missing referenced file fails P7 with the sheet-relative path" {
	run bash "$LINT" "$FIXTURES/files/missing_file.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 referenced file(s) missing under"*"gone_R2_001.fastq.gz"* ]]
}

@test "--files-root re-roots relative paths" {
	run bash "$LINT" --files-root "$BATS_TEST_TMPDIR" "$FIXTURES/files/exist_ok.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"4 referenced file(s) missing under $BATS_TEST_TMPDIR"* ]]
}

@test "--no-files skips P6 and P7 with one skip record" {
	# The sheet's only defect is the missing file, so with file checks
	# skipped the run is clean: that is what the flag is for.
	run bash "$LINT" --no-files "$FIXTURES/files/missing_file.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[SKIP] file checks skipped: --no-files"* ]]
	[[ "$output" != *"missing under"* ]]
	[[ "$output" != *"wildcard"* ]]
	[[ "$output" == *"missing_file.csv preflight: 15 ok, 0 warnings, 0 failed"* ]]
}

@test "swapped R1/R2 filename orientation warns as P8" {
	printf 'sample,fastq_1,fastq_2\ns1,a_R2_001.fastq.gz,a_R1_001.fastq.gz\n' \
		>"$BATS_TEST_TMPDIR/swapped.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/swapped.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[WARN] 1 row(s) have inconsistent R1/R2 filename orientation; first: line 2 ('a_R2_001.fastq.gz', 'a_R1_001.fastq.gz')"* ]]
}

@test "two files that both look like R1 warn as P8" {
	printf 'sample,fastq_1,fastq_2\ns1,x_R1_001.fastq.gz,y_R1_001.fastq.gz\n' \
		>"$BATS_TEST_TMPDIR/both-r1.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/both-r1.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[WARN] 1 row(s) have inconsistent R1/R2 filename orientation"* ]]
}

@test "filenames without orientation markers give P8 no signal" {
	printf 'sample,fastq_1,fastq_2\ns1,x.fq.gz,y.fq.gz\n' >"$BATS_TEST_TMPDIR/no-mark.csv"
	run bash "$LINT" --no-files "$BATS_TEST_TMPDIR/no-mark.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"[ OK ] R1/R2 filename orientation is consistent"* ]]
}

@test "a glob and a literal resolving to one file in one row fail" {
	# P4 compares raw strings and P6b only looks across rows, so a
	# wildcard collapsing onto its own row's literal used to pass clean.
	printf 'x' >"$BATS_TEST_TMPDIR/a.fq.gz"
	printf 'sample,fastq_1,fastq_2\ns1,a*.fq.gz,a.fq.gz\n' \
		>"$BATS_TEST_TMPDIR/same-row.csv"
	run bash "$LINT" "$BATS_TEST_TMPDIR/same-row.csv"
	[ "$status" -eq 1 ]
	[[ "$output" == *"[FAIL] 1 row(s) resolve fastq_1 and fastq_2 to the same file; first: line 2 ('a*.fq.gz', 'a.fq.gz')"* ]]
	# P4's own record stays honest about spelling, and the P6 success
	# record must not claim the expansion was collision-free.
	[[ "$output" == *"[ OK ] no row repeats the same value in fastq_1 and fastq_2"* ]]
	[[ "$output" != *"wildcard cell(s) expand to a single file"* ]]
}
