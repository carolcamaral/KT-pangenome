# KT-pangenome

Pipeline for building a human pangenome variation graph from Oxford Nanopore (ONT) long-read sequencing data, designed to run on the [Setonix HPC](https://pawsey.org.au/systems/setonix/) at the Pawsey Supercomputing Research Centre.

The pipeline takes raw ONT FASTQs, aligns them to GRCh38, calls variants per sample, merges them into a cohort VCF, and constructs a pangenome graph using `vg autoindex` for downstream mapping with `vg giraffe`.

---

## Pipeline overview

```
ONT FASTQs
    │
    ▼
01_inspect.sh       Inspect reads, confirm platform, download GRCh38 reference
    │
    ▼
02_prep.sh          Prepare sample list and directory structure
    │
    ▼
02_align.sh         Align reads to GRCh38 with minimap2
    │
    ▼
03_variant_call.sh  Call variants per sample with Clair3 ONT model via Singularity
    │
    ▼
04_merge_vcfs.sh    Merge per-sample VCFs into cohort VCF with bcftools
    │
    ▼
05_build_pangenome.sh   Build pangenome graph with vg autoindex (giraffe workflow)
```

---

## Input data

| Item | Path |
|------|------|
| ONT FASTQs | `/scratch/pawsey1276/Projects/1457s2_KT_FASTQ/` |
| Reference genome | GRCh38 no-alt analysis set (downloaded in step 01) |
| Working directory | `/scratch/pawsey1276/cdoamaral/KT-pangenome/` |

---

## Output structure

```
KT-pangenome/
├── reference/          GRCh38_no_alt.fa + .fai index
├── qc/                 Platform check report
├── alignments/         Per-sample sorted BAMs
├── variant_calls/      Per-sample VCFs
├── merged_vcf/         all_samples_merged.vcf.gz
├── pangenome/          kt_pangenome.giraffe.gbz, .dist, .min
└── logs/               SLURM stdout/stderr per step
```

---

## Tools and modules

| Tool | Version | Used in |
|------|---------|---------|
| minimap2 | via Pawsey module | 02_align.sh |
| samtools | 1.15 | 02_align.sh, 05_build_pangenome.sh |
| Clair3 | v1.0.10 (Singularity) | 03_variant_call.sh |
| bcftools | 1.15 | 04_merge_vcfs.sh |
| vg | 1.72.0 | 05_build_pangenome.sh |

Modules are loaded from the project-specific stack:
```bash
module use /software/projects/pawsey1276/modulefiles
```

---

## Clair3 setup

Clair3 runs via a Singularity container and must be pulled before submitting step 03. Pull it once interactively:

```bash
module load singularity/4.1.0-slurm
singularity pull tools/containers/clair3_v1.0.10.sif docker://hkubal/clair3:v1.0.10
```

The ONT model used is bundled inside the container at `/opt/models/ont` (R10.4.1 chemistry). For older R9.4.1 data, change `CLAIR3_MODEL` in the script to `/opt/models/ont_r9`.

Per-sample outputs are written to `variant_calls/{SAMPLE_ID}/` and include:

| File | Description |
|------|-------------|
| `merge_output.vcf.gz` | Final merged VCF (main output) |
| `pileup.vcf.gz` | Pileup model calls |
| `full_alignment.vcf.gz` | Full alignment model calls |

---

## Usage

**Step 1** runs interactively (short, ~1h):
```bash
salloc --account=pawsey1276 --partition=work --cpus-per-task=4 --mem=16G --time=01:00:00
bash 01_inspect.sh
```

**Steps 02 to 05** are submitted as SLURM jobs:
```bash
sbatch 02_prep.sh
sbatch 02_align.sh
sbatch 03_variant_call.sh
sbatch 04_merge_vcfs.sh
sbatch 05_build_pangenome.sh
```

Step 05 requests 32 CPUs, 230 GB RAM, and up to 24 hours — size accordingly.

---

## After building the pangenome

Map new reads with vg giraffe:
```bash
vg giraffe -Z pangenome/kt_pangenome.giraffe.gbz -f reads.fastq.gz -o BAM > aligned.bam
```

Check graph stats:
```bash
vg stats -z pangenome/kt_pangenome.giraffe.gbz
```

---

## Notes

- Large data files (BAMs, FASTQs, FASTAs, VCFs, graph indexes) are excluded from this repository via `.gitignore`. Only pipeline scripts are versioned here.
- The input FASTQ directory is read-only and shared across the project allocation `pawsey1276`.
