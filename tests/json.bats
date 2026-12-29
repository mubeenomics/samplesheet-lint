#!/usr/bin/env bats

# JSON Lines mode: --json and LOGSHURU_FORMAT=json both select it, every
# record carries the documented schema, and the summary record holds the
# tally that mirrors the exit status.

bats_require_minimum_version 1.5.0

# shellcheck source=test_helper.bash
source "$BATS_TEST_DIRNAME/test_helper.bash"

setup() {
	setup_lint
}

@test "--json emits one record per finding plus a summary record" {
	run bash "$LINT" --json --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | jq -s -e '
		length == 21 and
		(all(.[]; .status != null and .level != null and .message != null)) and
		(.[-1].status == "summary") and
		(.[-1].level == "INFO") and
		(.[-1].message == "clean.csv preflight: 15 ok, 0 warnings, 0 failed; fixes applied: 0, skipped: 1") and
		([.[] | select(.status == "section") | .message] ==
			["Structure", "Sample identifiers", "Read pairs", "Summary"])
	' >/dev/null
}

@test "JSON records map statuses onto severities" {
	run bash "$LINT" --json --no-files "$FIXTURES/broken.csv"
	[ "$status" -eq 1 ]
	printf '%s\n' "$output" | jq -s -e '
		([.[] | select(.status == "fail")] | length) == 5 and
		([.[] | select(.status == "warn")] | length) == 3 and
		([.[] | select(.status == "fail" and .level == "ERROR")] | length) == 5 and
		([.[] | select(.status == "warn" and .level == "WARNING")] | length) == 3 and
		(.[-1].message == "broken.csv preflight: 7 ok, 3 warnings, 5 failed; fixes applied: 0, skipped: 1")
	' >/dev/null
}

@test "JSON records render one object per line" {
	run bash "$LINT" --json --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	while IFS= read -r line; do
		printf '%s\n' "$line" | jq -e . >/dev/null
	done <<<"$output"
}

@test "LOGSHURU_FORMAT=json selects JSON without the flag" {
	run env LOGSHURU_FORMAT=json bash "$LINT" --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | jq -s -e '.[-1].status == "summary"' >/dev/null
}

@test "JSON mode keeps the exit-status contract" {
	run bash "$LINT" --json --no-files "$FIXTURES/clean.csv"
	[ "$status" -eq 0 ]

	run bash "$LINT" --json --no-files "$FIXTURES/broken.csv"
	[ "$status" -eq 1 ]

	run --separate-stderr bash "$LINT" --json "$BATS_TEST_TMPDIR/absent.csv"
	[ "$status" -eq 2 ]
	[[ "$stderr" == *"ERROR: sample sheet not found"* ]]
}
