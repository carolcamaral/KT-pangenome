#!/bin/bash
#SBATCH --job-name=align
#SBATCH --ntasks=1
#SBATCH --output=logs/align_%A_%a.out
#SBATCH --error=logs/align_%A_%a.err
#
# NOTE: --account, --partition, --cpus-per-task, --mem, --time, and --array
# should be supplied on the command line (or #SBATCH lines added) because they
# come from config.sh. Recommended submission:
#
#   N=$(wc -l < work_dir/sample_list.txt)
#   sbatch --account=ACCT --partition=PART \
#          --cpus-per-task=16 --mem=64G --time=12:00:00 \
#          --array=1-${N}%20 02_align.sh
#
# Or use the submit helper:  bash submit.sh align
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

# ============================================================================
# PLATFORM -> minimap2 preset
# ============================================================================
case "${PLATFORM}" in
    ont)  MM2_PRESET="map-ont";  RG_PL="ONT" ;;
    hifi) MM2_PRESET="map-hifi"; RG_PL="PACBIO" ;;
    pb)   MM2_PRESET="map-pb";   RG_PL="PACBIO" ;;
    *)
        echo "ERROR: Unknown PLATFORM='${PLATFORM}'. Use: ont, hifi, or pb."
        exit 1
        ;;
esac

# ============================================================================
# LOAD TOOLS
# ============================================================================
[ -n "${MINIMAP2_BIN_DIR}" ] && export PATH="${MINIMAP2_BIN_DIR}:${PATH}"
[ -n "${MODULE_SAMTOOLS}" ] && module load "${MODULE_SAMTOOLS}" 2>/dev/null || true

for tool in minimap2 samtools; do
    if ! command -v "$tool" &>/dev/null; then
        echo "ERROR: ${tool} not found. Check PATH / modules in config.sh."
        exit 1
    fi
done

# ============================================================================
# PICK THIS TASK'S SAMPLE
# ============================================================================
if [ ! -f "${SAMPLE_LIST}" ]; then
    echo "ERROR: sample_list.txt not found at ${SAMPLE_LIST}"
    echo "Run: bash 02_prep.sh"
    exit 1
fi

N_SAMPLES=$(wc -l < "${SAMPLE_LIST}")
TASK_ID="${SLURM_ARRAY_TASK_ID:-1}"
CPUS="${SLURM_CPUS_PER_TASK:-${ALIGN_CPUS}}"

FASTQ=$(sed -n "${TASK_ID}p" "${SAMPLE_LIST}")
if [ -z "${FASTQ}" ] || [ ! -f "${FASTQ}" ]; then
    echo "ERROR: No valid FASTQ for array task ${TASK_ID}"
    exit 1
fi

SAMPLE_ID=$(derive_sample_id "${FASTQ}")
BAM_OUT="${ALIGN_DIR}/${SAMPLE_ID}.sorted.bam"

echo "======================================================================"
echo "ALIGNMENT: ${SAMPLE_ID} (task ${TASK_ID}/${N_SAMPLES})"
echo "======================================================================"
echo "Input:     ${FASTQ} ($(du -h "${FASTQ}" | cut -f1))"
echo "Output:    ${BAM_OUT}"
echo "Reference: ${REF_FASTA}"
echo "Platform:  ${PLATFORM} -> minimap2 -x ${MM2_PRESET}, PL:${RG_PL}"
echo "Threads:   ${CPUS}"
echo "Start:     $(date)"
echo ""

# ============================================================================
# SKIP IF DONE
# ============================================================================
if [ -f "${BAM_OUT}" ] && [ -f "${BAM_OUT}.bai" ] && [ -f "${STATS_DIR}/${SAMPLE_ID}.flagstat.txt" ]; then
    echo ">>> Already completed — BAM, index, and stats all exist. Skipping."
    exit 0
fi

# ============================================================================
# ALIGN
# ============================================================================
mkdir -p "${ALIGN_DIR}" "${STATS_DIR}"

echo ">>> Running minimap2 + samtools sort..."
minimap2 \
    -a \
    -x "${MM2_PRESET}" \
    -t "${CPUS}" \
    --MD \
    -Y \
    -R "@RG\tID:${SAMPLE_ID}\tSM:${SAMPLE_ID}\tPL:${RG_PL}\tLB:${SAMPLE_ID}" \
    "${REF_FASTA}" \
    "${FASTQ}" \
    2> "${STATS_DIR}/${SAMPLE_ID}.minimap2.log" \
  | samtools sort \
        -@ 4 \
        -m 4G \
        -o "${BAM_OUT}" \
        -

echo ">>> Indexing BAM..."
samtools index -@ 4 "${BAM_OUT}"

# ============================================================================
# STATS
# ============================================================================
echo ">>> Computing alignment stats..."
samtools flagstat "${BAM_OUT}" > "${STATS_DIR}/${SAMPLE_ID}.flagstat.txt"
samtools stats    "${BAM_OUT}" | grep "^SN" > "${STATS_DIR}/${SAMPLE_ID}.stats.txt"

MAPPED=$(grep "reads mapped:"   "${STATS_DIR}/${SAMPLE_ID}.stats.txt" | head -1 | awk '{print $NF}')
AVG_LEN=$(grep "average length:" "${STATS_DIR}/${SAMPLE_ID}.stats.txt" | awk '{print $NF}')
if [ -n "${MAPPED}" ] && [ -n "${AVG_LEN}" ] && [ "${MAPPED}" -gt 0 ]; then
    COVERAGE=$(echo "scale=1; ${MAPPED} * ${AVG_LEN} / ${GENOME_SIZE}" | bc)
    echo "    Estimated coverage: ${COVERAGE}x" | tee "${STATS_DIR}/${SAMPLE_ID}.coverage.txt"
fi

echo ""
echo ">>> Flagstat summary:"
cat "${STATS_DIR}/${SAMPLE_ID}.flagstat.txt"

echo ""
echo "======================================================================"
echo "ALIGNMENT COMPLETE: ${SAMPLE_ID}"
echo "End:       $(date)"
echo "BAM size:  $(du -h "${BAM_OUT}" | cut -f1)"
echo "======================================================================"
