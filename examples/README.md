# Example sheets

Both sheets use illustrative FASTQ file names, so run them with `--no-files`
(or replace the paths with real ones and drop the flag):

```bash
samplesheet-lint --no-files examples/paired-ok.csv      # exit 0
samplesheet-lint --no-files examples/paired-broken.csv  # exit 1
```

## `paired-ok.csv`

A clean three-sample paired sheet: the full table is green apart from the
`--no-files` skip record, and the summary ends `15 ok, 0 warnings, 0 failed`.

## `paired-broken.csv`

Four findings, one record each, exit 1:

| Check | Finding |
| --- | --- |
| I2 | `sampleA` appears on lines 2 and 3 (duplicate sample ID) |
| P2 | line 4 has an empty `fastq_2` while other rows are populated |
| P3 | `fastq_1` has 4 populated cells but `fastq_2` has 3 |
| P5 | `sampleB_R1_001.fastq.gz` is referenced by lines 3 and 4 |

Add `--strict` to any sheet to make its warnings fail the run too.
