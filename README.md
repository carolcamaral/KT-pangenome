# Pangenome pipeline (generic)

ONT/long-read → minimap2 → Clair3 → bcftools merge → `vg autoindex` pangenome.
Originally built for the KT cohort on Pawsey Setonix; now generic — point it
at any cohort of FASTQs by editing `config.sh`.

## Pipeline

```
01_inspect.sh       Download reference, inspect random samples
02_prep.sh          Generate sample_list.txt, verify tools
02_align.sh         Per-sample minimap2 alignment (SLURM array)
03_variant_call.sh  Per-sample Clair3 variant calling (SLURM array)
04_merge_vcfs.sh    Filter PASS + normalize + bcftools merge
05_build_pangenome.sh  vg autoindex --workflow giraffe
```

## Quick start

1. Edit `config.sh`. Minimum required changes:

   | Variable            | What to set it to                                        |
   |---------------------|----------------------------------------------------------|
   | `PROJECT_NAME`      | Short name for your cohort — used in output filenames    |
   | `FASTQ_DIR`         | Directory of input FASTQs (read-only)                    |
   | `WORK_DIR`          | Writable directory where all output goes                 |
   | `SAMPLE_GLOB`       | Filename pattern, e.g. `"*.fastq.gz"`                    |
   | `SAMPLE_ID_REGEX`   | sed expression that strips suffix to get sample ID       |
   | `SLURM_ACCOUNT`     | Your SLURM account                                       |
   | `SLURM_PARTITION`   | Your SLURM partition                                     |

2. Run interactively to download reference and inspect reads:
   ```
   bash 01_inspect.sh
   ```

3. Generate sample list and verify tools:
   ```
   bash 02_prep.sh
   ```

4. Submit the rest — either step by step or chained with dependencies:
   ```
   bash submit.sh all
   ```

## How sample IDs are derived

Each file matching `SAMPLE_GLOB` is turned into a sample ID by applying
`SAMPLE_ID_REGEX` (a sed expression) to its basename.

Examples:

| FASTQ filename              | `SAMPLE_GLOB`         | `SAMPLE_ID_REGEX`                   | Sample ID     |
|-----------------------------|-----------------------|-------------------------------------|---------------|
| `KT-001_DNA_FASTQ.fastq.gz` | `*_DNA_FASTQ.fastq.gz`| `s/_DNA_FASTQ\.fastq\.gz$//`        | `KT-001`      |
| `HG00123.fastq.gz`          | `*.fastq.gz`          | `s/\.fastq\.gz$//`                  | `HG00123`     |
| `patient_A01.ont.fq.gz`     | `*.ont.fq.gz`         | `s/\.ont\.fq\.gz$//`                | `patient_A01` |

Verify the extraction is correct by running `bash 02_prep.sh` — it prints
the first three `path -> sample_id` mappings.

## Directory layout

Everything lands under `WORK_DIR`:

```
WORK_DIR/
├── reference/                          # reference FASTA + .fai
├── qc/
│   └── platform_check.txt              # from 01_inspect.sh
├── alignments/
│   ├── <sample_id>.sorted.bam(.bai)
│   └── stats/<sample_id>.{flagstat,stats,coverage}.txt
├── variant_calls/
│   └── <sample_id>/merge_output.vcf.gz
├── merged_vcf/
│   ├── filtered_per_sample/<sample_id>.pass.norm.vcf.gz
│   └── all_samples_merged.vcf.gz
├── pangenome/
│   ├── <PROJECT_NAME>.giraffe.gbz
│   ├── <PROJECT_NAME>.dist
│   └── <PROJECT_NAME>.min
├── logs/
├── tools/containers/clair3_latest.sif
└── sample_list.txt
```

## Platform support

Set `PLATFORM` in `config.sh`:

| Value    | minimap2 preset | Clair3 `--platform` | Read-group PL |
|----------|-----------------|---------------------|---------------|
| `ont`    | `map-ont`       | `ont`               | `ONT`         |
| `hifi`   | `map-hifi`      | `hifi`              | `PACBIO`      |
| `pb`     | `map-pb`        | `ilmn`              | `PACBIO`      |

Also update `CLAIR3_MODEL` to match your chemistry.

## Before first run: pull the Clair3 container

```
module load singularity
export SINGULARITY_CACHEDIR="${WORK_DIR}/tools/singularity_cache"
export SINGULARITY_TMPDIR="${WORK_DIR}/tools/singularity_tmp"
mkdir -p "$SINGULARITY_CACHEDIR" "$SINGULARITY_TMPDIR" "$(dirname "${CLAIR3_SIF}")"
singularity pull "${CLAIR3_SIF}" "${CLAIR3_DOCKER_IMAGE}"
```

On Pawsey (and similar sites with small home-directory quotas) the
`SINGULARITY_CACHEDIR`/`SINGULARITY_TMPDIR` exports are important — without
them the pull will blow through your home quota.

## Resuming / rerunning

Every step is idempotent: if the expected output for a sample already exists,
the array task exits cleanly. You can safely resubmit after fixing a few
failed samples.

## Notes

- `work` partitions on Pawsey Setonix cap at 24h / 245 GB — the defaults in
  `config.sh` are set below those limits. Raise them only if your scheduler
  allows more.
- `vg view -g <gbz> > graph.gfa` for visualization (Bandage / Sequence Tube
  Map) is not part of the pipeline; run it interactively.
