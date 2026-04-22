#!/bin/bash
###############################################################################
# Pangenome pipeline — shared configuration
#
# Every pipeline script sources this file. Edit values here for your cohort.
# Do not run this file directly.
###############################################################################

# ============================================================================
# PROJECT / PATHS
# ============================================================================

# Short name used as prefix for output files (e.g. pangenome filename).
# Use letters, numbers, underscores only.
PROJECT_NAME="my_pangenome"

# Directory containing input FASTQ files (read-only — pipeline never writes here).
FASTQ_DIR="/path/to/fastq_dir"

# Working directory — ALL output goes here. Must be writable.
WORK_DIR="/path/to/work_dir"

# ============================================================================
# SAMPLE DISCOVERY
# ============================================================================
#
# The pipeline auto-discovers samples in FASTQ_DIR using SAMPLE_GLOB, then
# extracts the sample ID from each filename using SAMPLE_ID_REGEX.
#
# Examples:
#
#   Filenames like: SAMPLE123_DNA_FASTQ.fastq.gz
#     SAMPLE_GLOB="*_DNA_FASTQ.fastq.gz"
#     SAMPLE_ID_REGEX='s/_DNA_FASTQ\.fastq\.gz$//'
#
#   Filenames like: patient_A01.fastq.gz
#     SAMPLE_GLOB="*.fastq.gz"
#     SAMPLE_ID_REGEX='s/\.fastq\.gz$//'
#
#   Filenames like: HG00123.ont.fq.gz
#     SAMPLE_GLOB="*.ont.fq.gz"
#     SAMPLE_ID_REGEX='s/\.ont\.fq\.gz$//'
#
# SAMPLE_ID_REGEX is a sed expression applied to the BASENAME of each file.
# ============================================================================

SAMPLE_GLOB="*.fastq.gz"
SAMPLE_ID_REGEX='s/\.fastq\.gz$//'

# ============================================================================
# REFERENCE
# ============================================================================

# URL to download the reference from (only used by 01_inspect.sh if REF_FASTA
# doesn't already exist). Leave empty if you'll provide the reference yourself.
REF_URL="https://ftp.ncbi.nlm.nih.gov/genomes/all/GCA/000/001/405/GCA_000001405.15_GRCh38/seqs_for_alignment_pipelines.ucsc_ids/GCA_000001405.15_GRCh38_no_alt_analysis_set.fna.gz"

# Final path of the (uncompressed, indexed) reference FASTA.
REF_FASTA="${WORK_DIR}/reference/reference.fa"

# Approximate genome size in bp — used for coverage estimate only.
GENOME_SIZE=3100000000

# ============================================================================
# SEQUENCING PLATFORM
# ============================================================================
#
# Controls minimap2 preset, read-group PL tag, and Clair3 platform.
# Supported values:
#   "ont"       -> minimap2 -x map-ont,  Clair3 --platform=ont
#   "hifi"      -> minimap2 -x map-hifi, Clair3 --platform=hifi
#   "pb"        -> minimap2 -x map-pb,   Clair3 --platform=pb (CLR)
# ============================================================================

PLATFORM="ont"

# Clair3 model path (inside the container). Common values:
#   ONT R10.4.1:  /opt/models/ont
#   ONT R9.4.1:   /opt/models/ont_r9
#   PacBio HiFi:  /opt/models/hifi_revio  (check your container)
CLAIR3_MODEL="/opt/models/ont"

# ============================================================================
# TOOLS
# ============================================================================

# minimap2: leave empty to use system PATH, or set to a directory containing
# the minimap2 binary to prepend to PATH.
MINIMAP2_BIN_DIR=""

# Module strings (set empty string "" to skip a module load).
MODULE_SAMTOOLS="samtools"
MODULE_BCFTOOLS="bcftools"
MODULE_SINGULARITY="singularity"
MODULE_VG="vg"

# Extra 'module use' path (e.g. for custom modulefiles). Leave empty to skip.
MODULE_USE_PATH=""

# Clair3 container: path where the .sif will be stored / is expected.
CLAIR3_SIF="${WORK_DIR}/tools/containers/clair3_latest.sif"
# Docker image to pull from if the .sif doesn't exist.
CLAIR3_DOCKER_IMAGE="docker://hkubal/clair3:latest"

# ============================================================================
# SLURM
# ============================================================================

SLURM_ACCOUNT="your_account"
SLURM_PARTITION="work"

# Max concurrent array tasks (the "%N" in --array=1-N%M).
SLURM_MAX_CONCURRENT=20

# Per-phase resource requests
ALIGN_CPUS=16
ALIGN_MEM="64G"
ALIGN_TIME="12:00:00"

CLAIR3_CPUS=16
CLAIR3_MEM="64G"
CLAIR3_TIME="12:00:00"

MERGE_CPUS=16
MERGE_MEM="128G"
MERGE_TIME="24:00:00"

BUILD_CPUS=32
BUILD_MEM="230G"
BUILD_TIME="24:00:00"

# ============================================================================
# DERIVED PATHS (do not normally edit)
# ============================================================================

REF_DIR="${WORK_DIR}/reference"
QC_DIR="${WORK_DIR}/qc"
ALIGN_DIR="${WORK_DIR}/alignments"
STATS_DIR="${ALIGN_DIR}/stats"
VCALL_DIR="${WORK_DIR}/variant_calls"
MERGE_DIR="${WORK_DIR}/merged_vcf"
FILTERED_DIR="${MERGE_DIR}/filtered_per_sample"
PANGENOME_DIR="${WORK_DIR}/pangenome"
LOG_DIR="${WORK_DIR}/logs"
SAMPLE_LIST="${WORK_DIR}/sample_list.txt"
PANGENOME_PREFIX="${PANGENOME_DIR}/${PROJECT_NAME}"

# ============================================================================
# HELPER: derive sample ID from a FASTQ file path
# ============================================================================
derive_sample_id() {
    # $1 = full path to fastq
    basename "$1" | sed -E "${SAMPLE_ID_REGEX}"
}
export -f derive_sample_id
