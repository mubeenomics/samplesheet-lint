#!/usr/bin/env bats

# Argument handling and usage diagnostics: flags, the exit-2 class (bad
# flags, unreadable or empty sheets, unparseable headers), help, and
# version — all decided before any logging exists.

bats_require_minimum_version 1.5.0

# shellcheck source=test_helper.bash
source "$BATS_TEST_DIRNAME/test_helper.bash"

setup() {
	setup_lint
}

@test "no sheet is a usage error" {
	run --separate-stderr bash "$LINT"
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"ERROR: no sample sheet given"* ]]
	[[ "$stderr" == *"Usage:"* ]]
}

@test "a second positional argument is rejected" {
	run --separate-stderr bash "$LINT" "$FIXTURES/clean.csv" extra.csv
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"expected exactly one sample sheet, got extra argument: extra.csv"* ]]
}

@test "extra arguments after -- are rejected the same way" {
	run --separate-stderr bash "$LINT" -- "$FIXTURES/clean.csv" extra.csv
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"expected exactly one sample sheet"* ]]
}

@test "an unknown option is rejected" {
	run --separate-stderr bash "$LINT" --bogus "$FIXTURES/clean.csv"
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"ERROR: unknown option: --bogus"* ]]
	[[ "$stderr" == *"Usage:"* ]]
}

@test "options that require a value demand one" {
	run --separate-stderr bash "$LINT" --schema
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"--schema requires a value"* ]]

	run --separate-stderr bash "$LINT" --require
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"--require requires a column name"* ]]

	run --separate-stderr bash "$LINT" --unique
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"--unique requires a column name"* ]]

	run --separate-stderr bash "$LINT" --files-root
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"--files-root requires a directory path"* ]]
}

@test "an unknown schema value is rejected" {
	run --separate-stderr bash "$LINT" --schema bogus "$FIXTURES/clean.csv"
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"--schema must be auto, paired, or generic: bogus"* ]]
}

@test "a missing sheet file is exit 2" {
	run --separate-stderr bash "$LINT" "$BATS_TEST_TMPDIR/no-such.csv"
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"ERROR: sample sheet not found or unreadable"* ]]
}

@test "an empty sheet file is exit 2" {
	: >"$BATS_TEST_TMPDIR/empty.csv"
	run --separate-stderr bash "$LINT" "$BATS_TEST_TMPDIR/empty.csv"
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"ERROR: sample sheet is empty"* ]]
}

@test "a blank first line is an unparseable header" {
	printf '\ns1,a,b\n' >"$BATS_TEST_TMPDIR/no-header.csv"
	run --separate-stderr bash "$LINT" "$BATS_TEST_TMPDIR/no-header.csv"
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"ERROR: unparseable header: the first line"* ]]
}

@test "a --files-root that is not a directory is exit 2" {
	run --separate-stderr bash "$LINT" --files-root "$BATS_TEST_TMPDIR/absent-dir" "$FIXTURES/clean.csv"
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"ERROR: --files-root is not a directory"* ]]
}

@test "help prints usage on stdout and exits 0" {
	run --separate-stderr bash "$LINT" --help
	[ "$status" -eq 0 ]
	[[ "$output" == *"Usage: samplesheet-lint.sh [options] SAMPLESHEET"* ]]
	[[ "$output" == *"--strict"* ]]
	[[ "$output" == *"--version, -V"* ]]
	[[ "$output" == *"--help, -h"* ]]
	[[ "$stderr" == "" ]]
}

@test "version prints the pinned version and exits 0" {
	run --separate-stderr bash "$LINT" --version
	[ "$status" -eq 0 ]
	[ "$output" = "samplesheet-lint 1.0.0" ]
}

@test "a clean sheet passes with exit 0" {
	run bash "$LINT" --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	[[ "$output" == *"clean.csv preflight: 15 ok, 0 warnings, 0 failed"* ]]
}

@test "-- makes an option-looking argument the sheet" {
	cp "$FIXTURES/clean.csv" "$BATS_TEST_TMPDIR/-dash.csv"
	run bash -c 'cd "$1" && exec bash "$2" --no-files -- -dash.csv' \
		bash "$BATS_TEST_TMPDIR" "$LINT"
	[ "$status" -eq 0 ]
	[[ "$output" == *"-dash.csv preflight"* ]]
}
