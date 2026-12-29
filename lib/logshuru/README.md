# Bundled first-party library: logshuru

Both [samplesheet-lint](https://github.com/mubeenomics/samplesheet-lint) and
[logshuru](https://github.com/mubeenomics/logshuru) are created by Mohammed Mubeen
Shaikh under [mubeenomics](https://github.com/mubeenomics). logshuru is bundled here
as a version-pinned first-party library, with its own MIT license.

- Project: <https://github.com/mubeenomics/logshuru>
- Version: **v2.3.0**
- Tagged commit: `1005228b5321512ac432fc8954b8ff81c31e5934`
- Script artifact: <https://github.com/mubeenomics/logshuru/releases/download/v2.3.0/logshuru.sh>
- License source: <https://github.com/mubeenomics/logshuru/blob/v2.3.0/LICENSE>
- License: MIT, reproduced in `LICENSE`.

`logshuru.sh` is an unmodified logshuru release artifact. Checksums for the script
and license are recorded in `SHA256SUMS`. From this directory, verify with:

```bash
sha256sum -c SHA256SUMS
```

The tool sources this library directly from a checkout beside
`samplesheet-lint.sh`, or from an installed path
(`$HOME/.local/share/samplesheet-lint/logshuru/logshuru.sh`). No runtime download
is required. Update the pinned version, provenance, checksums, and license
together.
