# Shared test setup: point suites at the checkout's tool, expose the fixture
# directory, and pin logging settings so expectations never depend on the
# environment launching Bats. Exported because the suites consume them after
# sourcing this file.
export LINT="$BATS_TEST_DIRNAME/../samplesheet-lint.sh"
export FIXTURES="$BATS_TEST_DIRNAME/fixtures"

setup_lint() {
	export LOG_LEVEL=PROCESS
	export LOGSHURU_COLOR=never
	export LOGSHURU_OUTPUT=stdout
	export LOGSHURU_FORMAT=text
	unset LOGSHURU_FILE LOGSHURU_TZ LOGSHURU_TIMESTAMP_FORMAT
	unset LOGSHURU_SPLIT_LEVEL LOGSHURU_SANITIZE LOGSHURU_FILE_LOCK
}
