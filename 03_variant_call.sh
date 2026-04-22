#!/bin/bash
#SBATCH --job-name=clair3
#SBATCH --ntasks=1
#SBATCH --output=logs/clair3_%A_%a.out
#SBATCH --error=logs/clair3_%A_%a.err
#
# Submit via:  bash submit.sh variant_call
#   (or manually with --account, --partition, --cpus-per-task, --mem, --time,
#    and --array=1-N%M)
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

# ============================================================================
# PLATFORM for Clair3
# ============================================================================
case "${PLATFORM}" in
    ont)  CLAIR3_PLATFORM="ont"  ;;
    hifi) CLAIR3_PLATFORM="hifi" ;;
    pb)   CLAIR3_PLATFORM="ilmn" ;;  # Clair3 uses 'ilmn' for short; adjust as needed
    *)
        echo "ERROR: Unknown PLATFORM='${PLATFORM}'"
        exit 1
        ;;
esac

# ============================================================================
# LOAD MODULES
# ============================================================================
[ -n "${MODULE_SINGULARITY}" ] && module load "${MODULE_SINGULARITY}" 2>/dev/null || true

# ============================================================================
# VERIFY
# ============================================================================
if [ ! -f "${CLAIR3_SIF}" ]; then
    echo "ERROR: Clair3 container not found at ${CLAIR3_SIF}"
    echo "Pull it first with:"
    echo "  [ -n \"${MODULE_SINGULARITY}\" ] && module load ${MODULE_SINGULARITY}"
    echo "  export SINGULARITY_CACHEDIR=${WORK_DIR}/tools/singularity_cache"
    echo "  export SINGULARITY_TMPDIR=${WORK_DIR}/tools/singularity_tmp"
    echo "  mkdir -p \$SINGULARITY_CACHEDIR \$SINGULARITY_TMPDIR $(dirname ${CLAIR3_SIF})"
    echo "  singularity pull ${CLAIR3_SIF} ${CLAIR3_DOCKER_IMAGE}"
    exit 1
fi

if [ ! -f "${SAMPLE_LIST}" ]; then
    echo "ERROR: sample_list.txt not found at ${SAMPLE_LIST}"
    exit 1
fi

# ============================================================================
# THIS TASK'S SAMPLE
# ============================================================================
N_SAMPLES=$(wc -l < "${SAMPLE_LIST}")
TASK_ID="${SLURM_ARRAY_TASK_ID:-1}"
CPUS="${SLURM_CPUS_PER_TASK:-${CLAIR3_CPUS}}"

FASTQ=$(sed -n "${TASK_ID}p" "${SAMPLE_LIST}")
SAMPLE_ID=$(derive_sample_id "${FASTQ}")
BAM_IN="${ALIGN_DIR}/${SAMPLE_ID}.sorted.bam"
OUTPUT_DIR="${VCALL_DIR}/${SAMPLE_ID}"

echo "======================================================================"
echo "VARIANT CALLING: ${SAMPLE_ID} (task ${TASK_ID}/${N_SAMPLES})"
echo "======================================================================"
echo "BAM input:  ${BAM_IN}"
echo "Output dir: ${OUTPUT_DIR}"
echo "Reference:  ${REF_FASTA}"
echo "Platform:   ${CLAIR3_PLATFORM}"
echo "Model:      ${CLAIR3_MODEL}"
echo "Threads:    ${CPUS}"
echo "Start:      $(date)"
echo ""

if [ ! -f "${BAM_IN}" ]; then
    echo "ERROR: BAM not found: ${BAM_IN}"
    exit 1
fi
if [ ! -f "${BAM_IN}.bai" ]; then
    echo "ERROR: BAM index not found: ${BAM_IN}.bai"
    exit 1
fi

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
        --threads="${CPUS}" \
        --platform="${CLAIR3_PLATFORM}" \
        --model_path="${CLAIR3_MODEL}" \
        --sample_name="${SAMPLE_ID}" \
        --include_all_ctgs

echo ""
echo ">>> Clair3 finished"

if [ -f "${OUTPUT_DIR}/merge_output.vcf.gz" ]; then
    TOTAL=$(zcat "${OUTPUT_DIR}/merge_output.vcf.gz" | grep -cv "^#" || true)
    PASS=$(zcat "${OUTPUT_DIR}/merge_output.vcf.gz" | grep -v "^#" | awk '$7=="PASS"' | wc -l || true)
    echo ""
    echo ">>> Variant counts:"
    echo "    Total variants: ${TOTAL}"
    echo "    PASS variants:  ${PASS}"
else
    echo "WARNING: merge_output.vcf.gz not found — Clair3 may have failed"
    echo "Check logs in ${OUTPUT_DIR}/log/"
fi

echo ""
echo "======================================================================"
echo "VARIANT CALLING COMPLETE: ${SAMPLE_ID}"
echo "End: $(date)"
echo "======================================================================"
