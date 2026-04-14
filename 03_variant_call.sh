#!/bin/bash
#SBATCH --job-name=clair3_call
#SBATCH --account=pawsey1276
#SBATCH --partition=work
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=12:00:00
#SBATCH --array=1-189%20
#SBATCH --output=logs/clair3_%A_%a.out
#SBATCH --error=logs/clair3_%A_%a.err

###############################################################################
# PHASE 3: Variant calling with Clair3 (ONT model)
#
# - One array task per sample (189 total, max 20 concurrent)
# - Runs Clair3 via Singularity container
# - Outputs per-sample VCF
#
# INPUT (read-only):
#   /scratch/pawsey1276/Projects/1457s2_KT_FASTQ/ (not used directly)
#   /scratch/pawsey1276/cdoamaral/KT-pangenome/alignments/*.sorted.bam
#
# OUTPUT:
#   /scratch/pawsey1276/cdoamaral/KT-pangenome/variant_calls/{SAMPLE_ID}/
#     - merge_output.vcf.gz  (final merged VCF)
#     - pileup.vcf.gz        (pileup model calls)
#     - full_alignment.vcf.gz (full alignment model calls)
#
# BEFORE SUBMITTING:
#   1. Pull the Clair3 container:
#        module load singularity/4.1.0-slurm
#        singularity pull tools/containers/clair3_v1.0.10.sif docker://hkubal/clair3:v1.0.10
#   2. Ensure sample_list.txt exists
#   3. mkdir -p logs
#   4. sbatch 03_variant_call.sh
#
###############################################################################

set -euo pipefail

# ============================================================================
# PATHS
# ============================================================================
WORK_DIR="/scratch/pawsey1276/cdoamaral/KT-pangenome"
REF_FASTA="${WORK_DIR}/reference/GRCh38_no_alt.fa"
ALIGN_DIR="${WORK_DIR}/alignments"
VCALL_DIR="${WORK_DIR}/variant_calls"
SAMPLE_LIST="${WORK_DIR}/sample_list.txt"
CLAIR3_SIF="${WORK_DIR}/tools/containers/clair3_latest.sif"

# Clair3 ONT model — bundled inside the container
# For recent R10.4.1 chemistry use: /opt/models/ont
# For older R9.4.1 use: /opt/models/ont_r9
# Adjust if you know your exact chemistry
CLAIR3_MODEL="/opt/models/ont"

# ============================================================================
# LOAD MODULES
# ============================================================================
module load singularity/4.1.0-slurm 2>/dev/null || true

# ============================================================================
# VERIFY PREREQUISITES
# ============================================================================
if [ ! -f "${CLAIR3_SIF}" ]; then
    echo "ERROR: Clair3 container not found at ${CLAIR3_SIF}"
    echo "Pull it first:"
    echo "  module load singularity/4.1.0-slurm"
    echo "  singularity pull ${CLAIR3_SIF} docker://hkubal/clair3:v1.0.10"
    exit 1
fi

if [ ! -f "${SAMPLE_LIST}" ]; then
    echo "ERROR: sample_list.txt not found at ${SAMPLE_LIST}"
    exit 1
fi

# ============================================================================
# GET THIS TASK'S SAMPLE
# ============================================================================
FASTQ=$(sed -n "${SLURM_ARRAY_TASK_ID}p" "${SAMPLE_LIST}")
SAMPLE_ID=$(basename "${FASTQ}" _DNA_FASTQ.fastq.gz)
BAM_IN="${ALIGN_DIR}/${SAMPLE_ID}.sorted.bam"
OUTPUT_DIR="${VCALL_DIR}/${SAMPLE_ID}"

echo "======================================================================"
echo "VARIANT CALLING: ${SAMPLE_ID} (task ${SLURM_ARRAY_TASK_ID}/189)"
echo "======================================================================"
echo "BAM input:  ${BAM_IN}"
echo "Output dir: ${OUTPUT_DIR}"
echo "Reference:  ${REF_FASTA}"
echo "Model:      ${CLAIR3_MODEL}"
echo "Threads:    ${SLURM_CPUS_PER_TASK}"
echo "Start:      $(date)"
echo ""

# ============================================================================
# CHECK INPUT BAM EXISTS
# ============================================================================
if [ ! -f "${BAM_IN}" ]; then
    echo "ERROR: BAM not found: ${BAM_IN}"
    exit 1
fi

if [ ! -f "${BAM_IN}.bai" ]; then
    echo "ERROR: BAM index not found: ${BAM_IN}.bai"
    exit 1
fi

# ============================================================================
# SKIP IF ALREADY DONE
# ============================================================================
if [ -f "${OUTPUT_DIR}/merge_output.vcf.gz" ]; then
    echo ">>> Already completed — merge_output.vcf.gz exists. Skipping."
    exit 0
fi

# ============================================================================
# RUN CLAIR3
# ============================================================================
mkdir -p "${OUTPUT_DIR}"

echo ">>> Running Clair3..."

singularity exec \
    --bind "${WORK_DIR}:${WORK_DIR}" \
    --bind "${ALIGN_DIR}:${ALIGN_DIR}" \
    "${CLAIR3_SIF}" \
    /opt/bin/run_clair3.sh \
        --bam_fn="${BAM_IN}" \
        --ref_fn="${REF_FASTA}" \
        --output="${OUTPUT_DIR}" \
        --threads="${SLURM_CPUS_PER_TASK}" \
        --platform="ont" \
        --model_path="${CLAIR3_MODEL}" \
        --sample_name="${SAMPLE_ID}" \
        --include_all_ctgs

echo ""
echo ">>> Clair3 finished"

# ============================================================================
# QUICK STATS
# ============================================================================
if [ -f "${OUTPUT_DIR}/merge_output.vcf.gz" ]; then
    echo ""
    echo ">>> Variant counts:"

    # Count SNPs and indels using just zcat + grep (no bcftools dependency)
    TOTAL=$(zcat "${OUTPUT_DIR}/merge_output.vcf.gz" | grep -cv "^#" || true)
    PASS=$(zcat "${OUTPUT_DIR}/merge_output.vcf.gz" | grep -v "^#" | awk '$7=="PASS"' | wc -l || true)

    echo "  Total variants: ${TOTAL}"
    echo "  PASS variants:  ${PASS}"
else
    echo "WARNING: merge_output.vcf.gz not found — Clair3 may have failed"
    echo "Check logs in ${OUTPUT_DIR}/log/"
fi

echo ""
echo "======================================================================"
echo "VARIANT CALLING COMPLETE: ${SAMPLE_ID}"
echo "End: $(date)"
echo "======================================================================"
