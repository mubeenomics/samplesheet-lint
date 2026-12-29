#!/usr/bin/env bash
# ==============================================================================
# samplesheet-lint — validate a CSV/TSV sample sheet before any pipeline runs
# ==============================================================================
# Description: Structure, sample-identifier, read-pair, and user-declared checks
#              rendered as a readable status table with a summary-driven exit
#              status, powered by a vendored first-party logshuru copy.
# Usage: samplesheet-lint [options] SAMPLESHEET
# Requirements: Bash 4.2+; vendored logshuru v2.3.0 in lib/logshuru beside this
#               script, or installed at
#               $HOME/.local/share/samplesheet-lint/logshuru/logshuru.sh.
# Inputs:  A comma- or tab-separated sheet whose first line is the header.
# Outputs: One check record per finding, a summary tally line, and an exit
#          status: 0 clean (warnings pass unless --strict), 1 failed checks,
#          2 usage errors.
# Console: The check table is the product and goes to stdout; every LOGSHURU_*
#          setting (format, file copies, routing, timestamps) applies unchanged.
# ==============================================================================

# Reject undefined variables and propagate failures through functions.
set -Eeuo pipefail

# Tool version; keep RELEASING.md, the README install pin, and the
# --version test assertion in sync.
SAMPLESHEET_LINT_VERSION='1.0.0'

# The sample identifier column required by every schema.
ID_COLUMN='sample'

usage() {
	printf 'Usage: %s [options] SAMPLESHEET\n' "${0##*/}"
	printf '  --schema NAME       Schema: auto (default), paired, generic\n'
	printf '  --require COL       COL must be nonempty in every row (repeatable)\n'
	printf '  --unique COL        COL values must be unique (repeatable)\n'
	printf '  --allow-duplicates  Downgrade duplicate sample IDs from FAIL to WARN\n'
	printf '  --strict            Treat warnings as failures\n'
	printf '  --no-files          Skip file-existence and glob-expansion checks\n'
	printf '  --files-root DIR    Base directory for relative paths (default: sheet directory)\n'
	printf '  --json              Emit JSON Lines (shorthand for LOGSHURU_FORMAT=json)\n'
	printf '  --version, -V       Print the version and exit\n'
	printf '  --help, -h          Print this usage and exit\n'
	printf 'Exit: 0 clean (warnings pass unless --strict), 1 failed checks, 2 usage error.\n'
}

# Parse and validate every argument before logging exists: usage diagnostics
# are plain stderr lines with exit status 2, exactly like idat2vcf.
SCHEMA=auto
ALLOW_DUPLICATES=false
STRICT=false
NO_FILES=false
FILES_ROOT=''
JSON_FORMAT=false
SHEET=''
REQUIRE_COLS=()
UNIQUE_COLS=()

while (($# > 0)); do
	case "$1" in
	--schema)
		if [[ -z ${2:-} ]]; then
			printf 'ERROR: --schema requires a value: auto, paired, or generic\n' >&2
			usage >&2
			exit 2
		fi
		SCHEMA=$2
		shift
		;;
	--require)
		if [[ -z ${2:-} ]]; then
			printf 'ERROR: --require requires a column name\n' >&2
			usage >&2
			exit 2
		fi
		REQUIRE_COLS+=("$2")
		shift
		;;
	--unique)
		if [[ -z ${2:-} ]]; then
			printf 'ERROR: --unique requires a column name\n' >&2
			usage >&2
			exit 2
		fi
		UNIQUE_COLS+=("$2")
		shift
		;;
	--allow-duplicates) ALLOW_DUPLICATES=true ;;
	--strict) STRICT=true ;;
	--no-files) NO_FILES=true ;;
	--files-root)
		if [[ -z ${2:-} ]]; then
			printf 'ERROR: --files-root requires a directory path\n' >&2
			usage >&2
			exit 2
		fi
		FILES_ROOT=$2
		shift
		;;
	--json) JSON_FORMAT=true ;;
	--version | -V)
		printf 'samplesheet-lint %s\n' "$SAMPLESHEET_LINT_VERSION"
		exit 0
		;;
	--help | -h)
		usage
		exit 0
		;;
	--)
		shift
		break
		;;
	-*)
		printf 'ERROR: unknown option: %s\n' "$1" >&2
		usage >&2
		exit 2
		;;
	*)
		if [[ -n $SHEET ]]; then
			printf 'ERROR: expected exactly one sample sheet, got extra argument: %s\n' "$1" >&2
			usage >&2
			exit 2
		fi
		SHEET=$1
		;;
	esac
	shift
done
# Arguments after -- are positionals even when they start with a dash.
for arg in "$@"; do
	if [[ -n $SHEET ]]; then
		printf 'ERROR: expected exactly one sample sheet, got extra argument: %s\n' "$arg" >&2
		usage >&2
		exit 2
	fi
	SHEET=$arg
done

case "$SCHEMA" in
auto | paired | generic) ;;
*)
	printf 'ERROR: --schema must be auto, paired, or generic: %s\n' "$SCHEMA" >&2
	usage >&2
	exit 2
	;;
esac

# S1: the sheet must exist, be readable, and be nonempty before any output.
if [[ -z $SHEET ]]; then
	printf 'ERROR: no sample sheet given\n' >&2
	usage >&2
	exit 2
fi
if [[ ! -f $SHEET || ! -r $SHEET ]]; then
	printf 'ERROR: sample sheet not found or unreadable: %s\n' "$SHEET" >&2
	exit 2
fi
if [[ ! -s $SHEET ]]; then
	printf 'ERROR: sample sheet is empty: %s\n' "$SHEET" >&2
	exit 2
fi

# Relative FASTQ paths resolve against the sheet's directory unless overridden.
if [[ -z $FILES_ROOT ]]; then
	if [[ $SHEET == */* ]]; then
		FILES_ROOT=${SHEET%/*}
	else
		FILES_ROOT=.
	fi
elif [[ ! -d $FILES_ROOT ]]; then
	printf 'ERROR: --files-root is not a directory: %s\n' "$FILES_ROOT" >&2
	exit 2
fi

# A NUL byte cannot survive a line read: Bash drops it silently and every
# check would validate a mutated copy of the sheet. Probe before parsing
# and keep the line it lands on — read -d '' stops at a NUL (status 0) or
# at EOF (status 1), and the bytes before it count the lines.
NUL_LINE=0
NUL_PREFIX=''
if IFS= read -r -d '' NUL_PREFIX <"$SHEET"; then
	nls=${NUL_PREFIX//[!$'\n']/}
	NUL_LINE=$((${#nls} + 1))
fi
NUL_PREFIX=''

# An empty header line cannot become a table: it is an unparseable header.
HEADER_LINE=''
IFS= read -r HEADER_LINE <"$SHEET" || true
HEADER_LINE=${HEADER_LINE%$'\r'}
# Excel exports often prepend a UTF-8 byte-order mark: strip it so the
# first column reads as its real name, and flag it for Structure to report.
BOM_PRESENT=false
if [[ $HEADER_LINE == $'\xEF\xBB\xBF'* ]]; then
	HEADER_LINE=${HEADER_LINE#$'\xEF\xBB\xBF'}
	BOM_PRESENT=true
fi
if [[ -z ${HEADER_LINE//[[:space:]]/} ]]; then
	printf 'ERROR: unparseable header: the first line of %s is empty\n' "$SHEET" >&2
	exit 2
fi

# Locate the pinned logger beside this checkout first, then at the user-local
# installed copy; fail quietly with a pointer when neither exists.
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
LOGGER_PATH="${SCRIPT_DIR}/lib/logshuru/logshuru.sh"
if [[ ! -r $LOGGER_PATH ]]; then
	LOGGER_PATH="${HOME:-}/.local/share/samplesheet-lint/logshuru/logshuru.sh"
fi
if [[ ! -r $LOGGER_PATH ]]; then
	printf 'ERROR: vendored logshuru not found; expected %s/lib/logshuru/logshuru.sh\n' "$SCRIPT_DIR" >&2
	exit 2
fi
# Configure the format before sourcing: logshuru reads its settings at
# initialization time, so --json must land before the library loads.
if [[ $JSON_FORMAT == true ]]; then
	export LOGSHURU_FORMAT=json
fi
# shellcheck source=lib/logshuru/logshuru.sh
if ! source "$LOGGER_PATH"; then
	printf 'ERROR: failed to source logshuru: %s\n' "$LOGGER_PATH" >&2
	exit 2
fi

# One record per finding. The local warning tally is what --strict promotes:
# logshuru's counters are private, and report_summary only reports failures.
# report's own status is deliberately ignored: a failed write (closed pipe,
# full disk on LOGSHURU_FILE) must not abort the run mid-table — the summary
# record still runs and still owns the exit status.
WARNING_COUNT=0
check() {
	local status=$1
	shift
	if [[ $status == warn ]]; then
		WARNING_COUNT=$((WARNING_COUNT + 1))
	fi
	report "$status" "$@" || :
}

# Split one line on the sniffed delimiter into FIELDS. Bash drops trailing
# empty fields under a non-whitespace IFS, so pad from the delimiter count:
# a trailing delimiter must still read as an empty final field, which is
# exactly how an empty fastq_2 arrives.
FIELDS=()
split_row() {
	local line=$1 rest expected
	FIELDS=()
	IFS="$DELIM" read -r -a FIELDS <<<"$line"
	rest=${line//"$DELIM"/}
	expected=$((${#line} - ${#rest} + 1))
	while ((${#FIELDS[@]} < expected)); do
		FIELDS+=('')
	done
}

# Split a data row and record whether its fields align with the header.
# Misaligned rows already failed S4; column checks skip them rather than
# reading shifted values and inventing findings.
ROW_ALIGNED=false
split_row_checked() {
	split_row "$1"
	ROW_ALIGNED=false
	if ((${#FIELDS[@]} == HEADER_FIELD_COUNT)); then
		ROW_ALIGNED=true
	fi
}

# Turn a space-joined list of line numbers into "line N, line M" for the
# first three entries plus an "and K more" tail: one record per category,
# never a flood.
fmt_line_list() {
	local list=$1 out='' token more=0 n=0
	for token in $list; do
		if ((n < 3)); then
			out+="${out:+, }line $token"
		else
			more=$((more + 1))
		fi
		n=$((n + 1))
	done
	if ((more > 0)); then
		out+=", and $more more"
	fi
	printf '%s' "$out"
}

# Echo 1 or 2 when a filename carries an unambiguous _1/_2 or R1/R2
# orientation marker, else nothing: only clear signals judge a row (P8).
orient_mark() {
	local b=${1##*/}
	if [[ $b == *R1[^0-9]* || $b == *_1[^0-9]* || $b == *R1 || $b == *_1 ]]; then
		printf '1'
	elif [[ $b == *R2[^0-9]* || $b == *_2[^0-9]* || $b == *R2 || $b == *_2 ]]; then
		printf '2'
	fi
}

# Join arguments with ", " for column lists in check messages.
join_list() {
	local out='' item
	for item in "$@"; do
		out+="${out:+, }$item"
	done
	printf '%s' "$out"
}

# ==============================================================================
# READ THE SHEET
# ==============================================================================

ROWS=()
ROW_LINE_NOS=()
HEADER=''
LINE_NO=0
CRLF_COUNT=0
CR_HEADER=false
CR_ROW_COUNT=0
while IFS= read -r line || [[ -n $line ]]; do
	LINE_NO=$((LINE_NO + 1))
	if [[ $line == *$'\r' ]]; then
		line=${line%$'\r'}
		CRLF_COUNT=$((CRLF_COUNT + 1))
	fi
	# A CR with no LF after it is a classic-Mac ending (or a stray byte):
	# in the header it makes the whole sheet one line, and in a data line
	# it merges rows that no later split would ever see.
	if [[ $line == *$'\r'* ]]; then
		if ((LINE_NO == 1)); then
			CR_HEADER=true
		else
			CR_ROW_COUNT=$((CR_ROW_COUNT + 1))
		fi
	fi
	if ((LINE_NO == 1)); then
		HEADER=$line
		# The probe above stripped the BOM for its emptiness check;
		# strip it here too so Structure sees the real first column.
		HEADER=${HEADER#$'\xEF\xBB\xBF'}
		continue
	fi
	# Blank or whitespace-only lines carry no sample data and are not rows.
	if [[ -z $line || $line =~ ^[[:space:]]+$ ]]; then
		continue
	fi
	ROWS+=("$line")
	ROW_LINE_NOS+=("$LINE_NO")
done <"$SHEET"

# ==============================================================================
# STRUCTURE
# ==============================================================================

check section "Structure"

# S2: sniff one delimiter from the header. A mixed or absent delimiter means
# the sheet cannot be split honestly, so nothing downstream runs.
DELIM=''
header_commas=${HEADER//,/}
header_commas=$((${#HEADER} - ${#header_commas}))
header_tabs=${HEADER//$'\t'/}
header_tabs=$((${#HEADER} - ${#header_tabs}))
ROW_CHECKS=false
# A NUL byte refuses before anything is sniffed: a header that cannot be
# read honestly has no delimiter worth reporting either — a UTF-16 sheet
# is a NUL sheet, not a "no delimiter" one.
if ((NUL_LINE > 0)); then
	check fail "NUL byte on line $NUL_LINE; the sheet must be plain text"
	check skip 'sheet not parsed further: line reads drop NUL bytes silently'
# CR-only endings read the whole sheet as one line: the "header" is the
# file, so there is no honest delimiter to sniff or parse. A lone stray
# CR in an otherwise LF-separated header gets its own name.
elif [[ $CR_HEADER == true && $LINE_NO -eq 1 ]]; then
	check fail 'CR-only line endings (classic Mac); convert the sheet to LF or CRLF'
	check skip 'sheet not parsed further: the sheet reads as a single line'
elif [[ $CR_HEADER == true ]]; then
	check fail 'stray CR inside the header (line 1); convert the sheet to LF or CRLF'
	check skip 'sheet not parsed further: the header line contains a CR'
elif ((header_commas > 0 && header_tabs > 0)); then
	check fail 'header is ambiguous: it contains both comma and tab delimiters'
	check skip 'sheet not parsed further: no single delimiter could be honored'
elif ((header_commas > 0)); then
	DELIM=','
	check ok 'header delimiter: comma (CSV)'
	ROW_CHECKS=true
elif ((header_tabs > 0)); then
	DELIM=$'\t'
	check ok 'header delimiter: tab (TSV)'
	ROW_CHECKS=true
else
	check fail 'header contains no comma or tab delimiter'
	check skip 'sheet not parsed further: no delimiter to split fields on'
fi

if [[ $ROW_CHECKS == true ]]; then
	# S3: split the header, index its columns, and reject duplicate or empty
	# names. Later duplicates win the index; the finding already flags them.
	split_row "$HEADER"
	HEADER_FIELDS=("${FIELDS[@]}")
	HEADER_FIELD_COUNT=${#HEADER_FIELDS[@]}
	declare -A COL_INDEX=()
	HEADER_PROBLEMS=()
	declare -A SEEN_COLS=()
	for i in "${!HEADER_FIELDS[@]}"; do
		col=${HEADER_FIELDS[$i]}
		if [[ -z ${col//[[:space:]]/} ]]; then
			HEADER_PROBLEMS+=("empty name (column $((i + 1)))")
		elif [[ -n ${SEEN_COLS["$col"]+set} ]]; then
			HEADER_PROBLEMS+=("duplicate '$col' (columns $((SEEN_COLS["$col"] + 1)), $((i + 1)))")
		else
			SEEN_COLS["$col"]=$i
			COL_INDEX["$col"]=$i
		fi
	done
	if ((${#HEADER_PROBLEMS[@]} > 0)); then
		msg=''
		for i in "${!HEADER_PROBLEMS[@]}"; do
			if ((i < 3)); then
				msg+="${msg:+; }${HEADER_PROBLEMS[$i]}"
			fi
		done
		if ((${#HEADER_PROBLEMS[@]} > 3)); then
			msg+=", and $((${#HEADER_PROBLEMS[@]} - 3)) more"
		fi
		check fail "header problems: $msg"
	else
		check ok "header parsed: $HEADER_FIELD_COUNT columns (${HEADER_FIELDS[*]})"
	fi

	# S5: line endings, byte marks, and quoting. A CR inside a data line
	# or quoted CSV is refused honestly rather than linted wrong: one
	# FAIL, then no row checks at all. Quotes only matter in CSV — in TSV
	# a raw " is an ordinary character the split honors. A NUL byte or a
	# CR in the header refuses at S2, before this section can run.
	QUOTE_LINE=0
	if [[ $DELIM == ',' ]]; then
		if [[ $HEADER == *\"* ]]; then
			QUOTE_LINE=1
		elif ((${#ROWS[@]} > 0)); then
			for i in "${!ROWS[@]}"; do
				if [[ ${ROWS[$i]} == *\"* ]]; then
					QUOTE_LINE=${ROW_LINE_NOS[$i]}
					break
				fi
			done
		fi
	fi
	if ((CRLF_COUNT > 0)); then
		check warn "CRLF line endings in $CRLF_COUNT line(s); read as LF"
	fi
	if [[ $BOM_PRESENT == true ]]; then
		check warn 'UTF-8 BOM on line 1; stripped before parsing'
	fi
	if ((CR_ROW_COUNT > 0)); then
		check fail "CR line endings without LF in $CR_ROW_COUNT data line(s); convert the sheet to LF or CRLF"
		check skip 'row checks skipped: CR-terminated rows read as merged lines'
		ROW_CHECKS=false
	elif ((QUOTE_LINE > 0)); then
		check fail "quoted fields are not supported; convert the sheet to TSV (first quote on line $QUOTE_LINE)"
		check skip 'row checks skipped: quoted CSV cannot be split honestly'
		ROW_CHECKS=false
	elif ((CRLF_COUNT == 0)); then
		check ok 'LF line endings, no quoted fields'
	fi

	# S4: every data row must carry the header's field count.
	if [[ $ROW_CHECKS == true ]]; then
		if ((${#ROWS[@]} == 0)); then
			check ok 'no data rows (header only)'
		else
			BAD_ROWS=()
			for i in "${!ROWS[@]}"; do
				split_row_checked "${ROWS[$i]}"
				if [[ $ROW_ALIGNED != true ]]; then
					BAD_ROWS+=("line ${ROW_LINE_NOS[$i]} (${#FIELDS[@]} fields)")
				fi
			done
			if ((${#BAD_ROWS[@]} == 0)); then
				check ok "all ${#ROWS[@]} data rows have $HEADER_FIELD_COUNT fields"
			else
				examples=''
				for i in "${!BAD_ROWS[@]}"; do
					if ((i < 3)); then
						examples+="${examples:+, }${BAD_ROWS[$i]}"
					fi
				done
				msg="${#BAD_ROWS[@]} of ${#ROWS[@]} data rows have a field count other than $HEADER_FIELD_COUNT; first: $examples"
				if ((${#BAD_ROWS[@]} > 3)); then
					msg+=", and $((${#BAD_ROWS[@]} - 3)) more"
				fi
				check fail "$msg"
			fi
		fi
	fi
fi

# Everything below reads data rows: when the sheet could not be split
# honestly, only the Structure section ran and the summary decides.
if [[ $ROW_CHECKS == true ]]; then
	# The active schema decides which columns the identifier section
	# requires; auto-detect picks paired exactly when both fastq columns
	# are present under their exact names.
	EFFECTIVE_SCHEMA=$SCHEMA
	if [[ $SCHEMA == auto ]]; then
		if [[ -n ${COL_INDEX[fastq_1]+set} && -n ${COL_INDEX[fastq_2]+set} ]]; then
			EFFECTIVE_SCHEMA=paired
		else
			EFFECTIVE_SCHEMA=generic
		fi
	fi

	# ==============================================================================
	# SAMPLE IDENTIFIERS
	# ==============================================================================

	check section "Sample identifiers"

	REQUIRED_COLS=("$ID_COLUMN")
	if [[ $EFFECTIVE_SCHEMA == paired ]]; then
		REQUIRED_COLS+=(fastq_1 fastq_2)
	fi
	MISSING_COLS=()
	for col in "${REQUIRED_COLS[@]}"; do
		if [[ -z ${COL_INDEX["$col"]+set} ]]; then
			MISSING_COLS+=("$col")
		fi
	done
	if ((${#MISSING_COLS[@]})); then
		check fail "required column(s) missing: $(join_list "${MISSING_COLS[@]}")"
	else
		check ok "required column(s) present: $(join_list "${REQUIRED_COLS[@]}")"
	fi

	ID_PRESENT=false
	if [[ -n ${COL_INDEX["$ID_COLUMN"]+set} ]]; then
		ID_PRESENT=true
	fi

	if [[ $ID_PRESENT == true ]]; then
		id_index=${COL_INDEX["$ID_COLUMN"]}

		# I2: one ID per row. Whitespace-only IDs belong to I3, not here,
		# so empty values never read as duplicates of each other.
		declare -A id_lines=()
		dup_ids=()
		for ((i = 0; i < ${#ROWS[@]}; i++)); do
			split_row_checked "${ROWS[$i]}"
			if [[ $ROW_ALIGNED != true ]]; then
				continue
			fi
			id=${FIELDS[$id_index]}
			if [[ -z ${id//[[:space:]]/} ]]; then
				continue
			fi
			line_no=${ROW_LINE_NOS[$i]}
			if [[ -n ${id_lines["$id"]+set} ]]; then
				if [[ ${id_lines["$id"]} != *' '* ]]; then
					dup_ids+=("$id")
				fi
				id_lines["$id"]+=" $line_no"
			else
				id_lines["$id"]=$line_no
			fi
		done
		if ((${#dup_ids[@]})); then
			examples=''
			for ((i = 0; i < ${#dup_ids[@]}; i++)); do
				if ((i < 3)); then
					id=${dup_ids[$i]}
					examples+="${examples:+; }'$id' (lines ${id_lines["$id"]// /, })"
				fi
			done
			msg="${#dup_ids[@]} duplicate sample ID(s); first: $examples"
			if ((${#dup_ids[@]} > 3)); then
				msg+=", and $((${#dup_ids[@]} - 3)) more"
			fi
			if [[ $ALLOW_DUPLICATES == true ]]; then
				check warn "$msg"
			else
				check fail "$msg"
			fi
		else
			check ok "all ${#id_lines[@]} sample IDs are unique"
		fi

		# I3: empty or whitespace-only IDs.
		empty_id_lines=()
		for ((i = 0; i < ${#ROWS[@]}; i++)); do
			split_row_checked "${ROWS[$i]}"
			if [[ $ROW_ALIGNED != true ]]; then
				continue
			fi
			id=${FIELDS[$id_index]}
			if [[ -z ${id//[[:space:]]/} ]]; then
				empty_id_lines+=("${ROW_LINE_NOS[$i]}")
			fi
		done
		if ((${#empty_id_lines[@]})); then
			check fail "${#empty_id_lines[@]} row(s) have an empty sample ID; first: $(fmt_line_list "${empty_id_lines[*]}")"
		else
			check ok 'no empty sample IDs'
		fi
	fi

	# I4: whitespace at either edge of any field, header included: it
	# silently renames columns and paths, so it warns rather than fails.
	# It reads no ID column, so it runs even when I1 failed.
	ws_findings=()
	for ((i = 0; i < ${#HEADER_FIELDS[@]}; i++)); do
		f=${HEADER_FIELDS[$i]}
		if [[ $f == [[:space:]]* || $f == *[[:space:]] ]]; then
			ws_findings+=("line 1 column '$f'")
		fi
	done
	for ((i = 0; i < ${#ROWS[@]}; i++)); do
		split_row_checked "${ROWS[$i]}"
		if [[ $ROW_ALIGNED != true ]]; then
			continue
		fi
		for ((j = 0; j < ${#FIELDS[@]}; j++)); do
			f=${FIELDS[$j]}
			if [[ $f == [[:space:]]* || $f == *[[:space:]] ]]; then
				ws_findings+=("line ${ROW_LINE_NOS[$i]} column '${HEADER_FIELDS[$j]}'")
			fi
		done
	done
	if ((${#ws_findings[@]})); then
		examples=''
		for ((i = 0; i < ${#ws_findings[@]}; i++)); do
			if ((i < 3)); then
				examples+="${examples:+, }${ws_findings[$i]}"
			fi
		done
		msg="${#ws_findings[@]} field(s) have leading or trailing whitespace; first: $examples"
		if ((${#ws_findings[@]} > 3)); then
			msg+=", and $((${#ws_findings[@]} - 3)) more"
		fi
		check warn "$msg"
	else
		check ok 'no leading or trailing whitespace'
	fi

	if [[ $ID_PRESENT == true ]]; then
		id_index=${COL_INDEX["$ID_COLUMN"]}

		# I5: Nextflow tolerates more, so unsafe characters warn only. The
		# match runs under LC_ALL=C because bracket ranges follow the
		# collation: in en_US.UTF-8, [A-Za-z0-9] accepts 'café', which
		# would let this sheet pass on a UTF-8 desktop and warn in CI.
		saved_lc_all=${LC_ALL-}
		LC_ALL=C
		bad_ids=()
		for ((i = 0; i < ${#ROWS[@]}; i++)); do
			split_row_checked "${ROWS[$i]}"
			if [[ $ROW_ALIGNED != true ]]; then
				continue
			fi
			id=${FIELDS[$id_index]}
			if [[ -z ${id//[[:space:]]/} ]]; then
				continue
			fi
			if [[ ! $id =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
				bad_ids+=("'$id' (line ${ROW_LINE_NOS[$i]})")
			fi
		done
		LC_ALL=$saved_lc_all
		if ((${#bad_ids[@]})); then
			examples=''
			for ((i = 0; i < ${#bad_ids[@]}; i++)); do
				if ((i < 3)); then
					examples+="${examples:+, }${bad_ids[$i]}"
				fi
			done
			msg="${#bad_ids[@]} sample ID(s) outside [A-Za-z0-9][A-Za-z0-9._-]*; first: $examples"
			if ((${#bad_ids[@]} > 3)); then
				msg+=", and $((${#bad_ids[@]} - 3)) more"
			fi
			check warn "$msg"
		else
			check ok 'all sample IDs match [A-Za-z0-9][A-Za-z0-9._-]*'
		fi
	fi

	# ==============================================================================
	# READ PAIRS
	# ==============================================================================

	if [[ $EFFECTIVE_SCHEMA == paired && -n ${COL_INDEX[fastq_1]+set} && -n ${COL_INDEX[fastq_2]+set} ]]; then
		check section "Read pairs"
		f1_index=${COL_INDEX[fastq_1]}
		f2_index=${COL_INDEX[fastq_2]}

		f1_empty_lines=()
		f2_empty_lines=()
		f1_count=0
		f2_count=0
		p4_rows=()
		declare -A val_lines=()
		declare -A val_last_row=()
		dup_vals=()
		for ((i = 0; i < ${#ROWS[@]}; i++)); do
			split_row_checked "${ROWS[$i]}"
			if [[ $ROW_ALIGNED != true ]]; then
				continue
			fi
			line_no=${ROW_LINE_NOS[$i]}
			v1=${FIELDS[$f1_index]}
			v2=${FIELDS[$f2_index]}
			if [[ -z ${v1//[[:space:]]/} ]]; then
				f1_empty_lines+=("$line_no")
			else
				f1_count=$((f1_count + 1))
			fi
			if [[ -z ${v2//[[:space:]]/} ]]; then
				f2_empty_lines+=("$line_no")
			else
				f2_count=$((f2_count + 1))
			fi
			# P4: one row naming the same file on both sides.
			if [[ -n ${v1//[[:space:]]/} && $v1 == "$v2" ]]; then
				p4_rows+=("line $line_no ('$v1')")
			fi
			# P5: one raw value referenced by more than one row. The same
			# value twice inside one row is P4's finding, so a repeat on
			# the row that already owns it does not count here.
			for v in "$v1" "$v2"; do
				if [[ -z ${v//[[:space:]]/} ]]; then
					continue
				fi
				if [[ -n ${val_lines["$v"]+set} ]]; then
					if [[ ${val_last_row["$v"]} != "$i" ]]; then
						if [[ ${val_lines["$v"]} != *' '* ]]; then
							dup_vals+=("$v")
						fi
						val_lines["$v"]+=" $line_no"
						val_last_row["$v"]=$i
					fi
				else
					val_lines["$v"]=$line_no
					val_last_row["$v"]=$i
				fi
			done
		done

		# P1
		if ((${#f1_empty_lines[@]})); then
			check fail "${#f1_empty_lines[@]} row(s) have an empty fastq_1; first: $(fmt_line_list "${f1_empty_lines[*]}")"
		else
			check ok 'fastq_1 is populated in every row'
		fi

		# P2: empty R2 only matters while other rows carry one; an all-empty
		# R2 column is P3's count-mismatch finding.
		if ((${#f2_empty_lines[@]} > 0 && f2_count > 0)); then
			check fail "${#f2_empty_lines[@]} row(s) have an empty fastq_2 while other rows are populated; first: $(fmt_line_list "${f2_empty_lines[*]}")"
		else
			check ok 'fastq_2 population is consistent across rows'
		fi

		# P3
		if ((f1_count == f2_count)); then
			check ok "fastq_1 and fastq_2 counts agree ($f1_count each)"
		else
			check fail "fastq_1 has $f1_count populated cell(s) but fastq_2 has $f2_count"
		fi

		# P4
		if ((${#p4_rows[@]})); then
			examples=''
			for ((i = 0; i < ${#p4_rows[@]}; i++)); do
				if ((i < 3)); then
					examples+="${examples:+, }${p4_rows[$i]}"
				fi
			done
			msg="${#p4_rows[@]} row(s) repeat the same value in fastq_1 and fastq_2; first: $examples"
			if ((${#p4_rows[@]} > 3)); then
				msg+=", and $((${#p4_rows[@]} - 3)) more"
			fi
			check fail "$msg"
		else
			check ok 'no row repeats the same value in fastq_1 and fastq_2'
		fi

		# P5
		if ((${#dup_vals[@]})); then
			examples=''
			for ((i = 0; i < ${#dup_vals[@]}; i++)); do
				if ((i < 3)); then
					v=${dup_vals[$i]}
					examples+="${examples:+; }'$v' (lines ${val_lines["$v"]// /, })"
				fi
			done
			msg="${#dup_vals[@]} FASTQ value(s) referenced by more than one row; first: $examples"
			if ((${#dup_vals[@]} > 3)); then
				msg+=", and $((${#dup_vals[@]} - 3)) more"
			fi
			check fail "$msg"
		else
			check ok 'every FASTQ value is referenced by a single row'
		fi

		# P6/P7 need the filesystem; --no-files skips both with one skip
		# record so the table still explains the gap. P8 is name-based and
		# runs either way.
		if [[ $NO_FILES == true ]]; then
			check skip 'file checks skipped: --no-files'
		else
			declare -A ref_owner=()
			declare -A ref_line=()
			declare -A ref_raw=()
			declare -A ref_seen=()
			overlap_files=()
			same_row_files=()
			# Register one resolved file reference. When a later row
			# reaches the same file with a different spelling, that is
			# P6's expansion overlap; equal spellings are P5's duplicate
			# value finding and are not repeated here. One row reaching
			# the same file from both columns under different spellings
			# is P4's same-file-twice finding seen through a wildcard,
			# which a raw-string comparison cannot catch.
			register_ref() {
				local path=$1 row=$2 line_no=$3 raw=$4
				if [[ -n ${ref_owner["$path"]+set} ]]; then
					if [[ ${ref_raw["$path"]} == "$raw" || -n ${ref_seen["$path"]+set} ]]; then
						return
					fi
					ref_seen["$path"]=1
					if [[ ${ref_owner["$path"]} == "$row" ]]; then
						same_row_files+=("line $line_no ('${ref_raw["$path"]}', '$raw')")
						log DEBUG "same-row reference: $path" || :
					else
						overlap_files+=("$path (lines ${ref_line["$path"]}, $line_no)")
						log DEBUG "reference overlap: $path" || :
					fi
				else
					ref_owner["$path"]=$row
					ref_line["$path"]=$line_no
					ref_raw["$path"]=$raw
				fi
			}
			glob_bad=()
			glob_cells=0
			literal_count=0
			missing_files=()
			declare -A missing_seen=()
			for ((i = 0; i < ${#ROWS[@]}; i++)); do
				split_row_checked "${ROWS[$i]}"
				if [[ $ROW_ALIGNED != true ]]; then
					continue
				fi
				line_no=${ROW_LINE_NOS[$i]}
				for idx in "$f1_index" "$f2_index"; do
					v=${FIELDS[$idx]}
					if [[ -z ${v//[[:space:]]/} ]]; then
						continue
					fi
					col_name=${HEADER_FIELDS[$idx]}
					if [[ $v == /* ]]; then
						path=$v
					else
						path=$FILES_ROOT/$v
					fi
					if [[ $v == *[\*\?\[]* ]]; then
						glob_cells=$((glob_cells + 1))
						matches=()
						while IFS= read -r m; do
							matches+=("$m")
						done < <(compgen -G "$path")
						if ((${#matches[@]} != 1)); then
							# P6a: a broken cell fails before any of
							# its matches can join the overlap map.
							glob_bad+=("line $line_no $col_name '$v' matched ${#matches[@]} file(s)")
							for m in ${matches[@]+"${matches[@]}"}; do
								log DEBUG "wildcard '$v' matched: $m" || :
							done
						else
							register_ref "${matches[0]}" "$i" "$line_no" "$v"
						fi
					else
						literal_count=$((literal_count + 1))
						if [[ -f $path ]]; then
							register_ref "$path" "$i" "$line_no" "$v"
						else
							if [[ -z ${missing_seen["$v"]+set} ]]; then
								missing_seen["$v"]=1
								missing_files+=("$v")
							fi
							log DEBUG "missing file: $path" || :
						fi
					fi
				done
			done

			# P6a: every wildcard cell expands to exactly one file.
			# P6b: no file is matched by more than one row.
			if ((${#glob_bad[@]})); then
				examples=''
				for ((i = 0; i < ${#glob_bad[@]}; i++)); do
					if ((i < 3)); then
						examples+="${examples:+, }${glob_bad[$i]}"
					fi
				done
				msg="${#glob_bad[@]} wildcard cell(s) do not expand to exactly one file; first: $examples"
				if ((${#glob_bad[@]} > 3)); then
					msg+=", and $((${#glob_bad[@]} - 3)) more"
				fi
				check fail "$msg"
			fi
			if ((${#overlap_files[@]})); then
				examples=''
				for ((i = 0; i < ${#overlap_files[@]}; i++)); do
					if ((i < 3)); then
						examples+="${examples:+, }${overlap_files[$i]}"
					fi
				done
				msg="${#overlap_files[@]} file(s) matched by more than one row; first: $examples"
				if ((${#overlap_files[@]} > 3)); then
					msg+=", and $((${#overlap_files[@]} - 3)) more"
				fi
				check fail "$msg"
			fi
			if ((${#same_row_files[@]})); then
				examples=''
				for ((i = 0; i < ${#same_row_files[@]}; i++)); do
					if ((i < 3)); then
						examples+="${examples:+, }${same_row_files[$i]}"
					fi
				done
				msg="${#same_row_files[@]} row(s) resolve fastq_1 and fastq_2 to the same file; first: $examples"
				if ((${#same_row_files[@]} > 3)); then
					msg+=", and $((${#same_row_files[@]} - 3)) more"
				fi
				check fail "$msg"
			fi
			if ((${#glob_bad[@]} == 0 && ${#overlap_files[@]} == 0 && ${#same_row_files[@]} == 0)); then
				if ((glob_cells > 0)); then
					check ok "all $glob_cells wildcard cell(s) expand to a single file with no overlap"
				else
					check ok 'no wildcard cells in the sheet'
				fi
			fi

			# P7
			if ((${#missing_files[@]})); then
				names=''
				for ((i = 0; i < ${#missing_files[@]}; i++)); do
					if ((i < 10)); then
						names+="${names:+, }${missing_files[$i]}"
					fi
				done
				msg="${#missing_files[@]} referenced file(s) missing under $FILES_ROOT: $names"
				if ((${#missing_files[@]} > 10)); then
					msg+=", and $((${#missing_files[@]} - 10)) more"
				fi
				check fail "$msg"
			elif ((literal_count > 0)); then
				check ok "all $literal_count referenced file(s) exist under $FILES_ROOT"
			else
				check ok 'no literal file references to verify'
			fi
		fi

		# P8: only unambiguous filename markers judge a row, and only a
		# clear contradiction warns: both sides looking like R1 or R2, or
		# the sides being swapped.
		orient_bad=()
		for ((i = 0; i < ${#ROWS[@]}; i++)); do
			split_row_checked "${ROWS[$i]}"
			if [[ $ROW_ALIGNED != true ]]; then
				continue
			fi
			v1=${FIELDS[$f1_index]}
			v2=${FIELDS[$f2_index]}
			if [[ -z ${v1//[[:space:]]/} || -z ${v2//[[:space:]]/} ]]; then
				continue
			fi
			m1=$(orient_mark "$v1")
			m2=$(orient_mark "$v2")
			if [[ -n $m1 && -n $m2 ]] && [[ $m1 == "$m2" || ($m1 == 2 && $m2 == 1) ]]; then
				orient_bad+=("line ${ROW_LINE_NOS[$i]} ('${v1##*/}', '${v2##*/}')")
			fi
		done
		if ((${#orient_bad[@]})); then
			examples=''
			for ((i = 0; i < ${#orient_bad[@]}; i++)); do
				if ((i < 3)); then
					examples+="${examples:+, }${orient_bad[$i]}"
				fi
			done
			msg="${#orient_bad[@]} row(s) have inconsistent R1/R2 filename orientation; first: $examples"
			if ((${#orient_bad[@]} > 3)); then
				msg+=", and $((${#orient_bad[@]} - 3)) more"
			fi
			check warn "$msg"
		else
			check ok 'R1/R2 filename orientation is consistent'
		fi
	fi

	# ==============================================================================
	# GENERIC (user-declared)
	# ==============================================================================

	# --require/--unique apply whatever the active schema is: a flag does
	# what it says on any sheet.
	if ((${#REQUIRE_COLS[@]} + ${#UNIQUE_COLS[@]} > 0)); then
		check section "Generic"
		if ((${#REQUIRE_COLS[@]} > 0)); then
			for col in "${REQUIRE_COLS[@]}"; do
				if [[ -z ${COL_INDEX["$col"]+set} ]]; then
					check fail "required column '$col' not found in header"
					continue
				fi
				ci=${COL_INDEX["$col"]}
				empty_rows=()
				for ((i = 0; i < ${#ROWS[@]}; i++)); do
					split_row_checked "${ROWS[$i]}"
					if [[ $ROW_ALIGNED != true ]]; then
						continue
					fi
					if [[ -z ${FIELDS[$ci]//[[:space:]]/} ]]; then
						empty_rows+=("${ROW_LINE_NOS[$i]}")
					fi
				done
				if ((${#empty_rows[@]})); then
					check fail "${#empty_rows[@]} row(s) have an empty '$col'; first: $(fmt_line_list "${empty_rows[*]}")"
				else
					check ok "column '$col' is populated in every row"
				fi
			done
		fi
		if ((${#UNIQUE_COLS[@]} > 0)); then
			for col in "${UNIQUE_COLS[@]}"; do
				if [[ -z ${COL_INDEX["$col"]+set} ]]; then
					check fail "column '$col' not found in header"
					continue
				fi
				ci=${COL_INDEX["$col"]}
				# One value per row, so any repeat is a duplicate; empty
				# cells are G1's finding when the column is required, and
				# are not values to deduplicate here.
				declare -A g_val_lines=()
				g_dups=()
				for ((i = 0; i < ${#ROWS[@]}; i++)); do
					split_row_checked "${ROWS[$i]}"
					if [[ $ROW_ALIGNED != true ]]; then
						continue
					fi
					v=${FIELDS[$ci]}
					if [[ -z ${v//[[:space:]]/} ]]; then
						continue
					fi
					line_no=${ROW_LINE_NOS[$i]}
					if [[ -n ${g_val_lines["$v"]+set} ]]; then
						if [[ ${g_val_lines["$v"]} != *' '* ]]; then
							g_dups+=("$v")
						fi
						g_val_lines["$v"]+=" $line_no"
					else
						g_val_lines["$v"]=$line_no
					fi
				done
				if ((${#g_dups[@]})); then
					examples=''
					for ((i = 0; i < ${#g_dups[@]}; i++)); do
						if ((i < 3)); then
							v=${g_dups[$i]}
							examples+="${examples:+; }'$v' (lines ${g_val_lines["$v"]// /, })"
						fi
					done
					msg="${#g_dups[@]} duplicate value(s) in '$col'; first: $examples"
					if ((${#g_dups[@]} > 3)); then
						msg+=", and $((${#g_dups[@]} - 3)) more"
					fi
					check fail "$msg"
				else
					check ok "column '$col' has ${#g_val_lines[@]} unique value(s)"
				fi
			done
		fi
	fi
fi

# ==============================================================================
# SUMMARY
# ==============================================================================

# The summary tally owns the exit decision. Its own section separates the
# tally from the last check section without a bare newline: a section
# record reaches JSON mode and LOGSHURU_FILE copies too. --strict
# additionally promotes the local warning count, and its note goes to
# stderr so the table on stdout stays machine-parseable.
check section 'Summary'
summary_status=0
report_summary "${SHEET##*/} preflight" || summary_status=$?
if ((summary_status != 0)); then
	exit 1
fi
if [[ $STRICT == true && $WARNING_COUNT -gt 0 ]]; then
	printf 'strict mode: %d warning(s) treated as failure\n' "$WARNING_COUNT" >&2
	exit 1
fi
exit 0
