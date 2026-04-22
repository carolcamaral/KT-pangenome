#!/bin/bash
#SBATCH --job-name=merge_vcfs
#SBATCH --ntasks=1
#SBATCH --output=logs/merge_vcfs_%j.out
#SBATCH --error=logs/merge_vcfs_%j.err
#
# Submit via:  bash submit.sh merge_vcfs
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

mkdir -p "${FILTERED_DIR}" "${MERGE_DIR}"

[ -n "${MODULE_BCFTOOLS}" ] && module load "${MODULE_BCFTOOLS}" 2>/dev/null || true
[ -n "${MODULE_SAMTOOLS}" ] && module load "${MODULE_SAMTOOLS}" 2>/dev/null || true

CPUS="${SLURM_CPUS_PER_TASK:-${MERGE_CPUS}}"

echo "======================================================================"
echo "PHASE 4: Merge VCFs"
echo "======================================================================"
echo "Start: $(date)"
echo ""

# ============================================================================
# STEP 1: Filter + normalize each sample VCF
# ============================================================================
echo ">>> Step 1: Filtering PASS variants and normalizing per sample..."

# Iterate over sample IDs derived from sample_list.txt — no hardcoded prefix.
if [ ! -f "${SAMPLE_LIST}" ]; then
    echo "ERROR: ${SAMPLE_LIST} not found. Run 02_prep.sh first."
    exit 1
fi

SAMPLE_COUNT=0
MISSING=0
while IFS= read -r fq; do
    SAMPLE_ID=$(derive_sample_id "${fq}")
    INPUT_VCF="${VCALL_DIR}/${SAMPLE_ID}/merge_output.vcf.gz"
    FILTERED_VCF="${FILTERED_DIR}/${SAMPLE_ID}.pass.norm.vcf.gz"

    if [ ! -f "${INPUT_VCF}" ]; then
        echo "    WARNING: No VCF for ${SAMPLE_ID} — skipping"
        MISSING=$((MISSING + 1))
        continue
    fi

    if [ -f "${FILTERED_VCF}" ] && [ -f "${FILTERED_VCF}.tbi" ]; then
        SAMPLE_COUNT=$((SAMPLE_COUNT + 1))
        continue
    fi

    echo "    Processing ${SAMPLE_ID}..."
    bcftools view -f PASS "${INPUT_VCF}" \
      | bcftools norm -f "${REF_FASTA}" -m -both \
      | bcftools sort -Oz -o "${FILTERED_VCF}"
    bcftools index -t "${FILTERED_VCF}"

    SAMPLE_COUNT=$((SAMPLE_COUNT + 1))
done < "${SAMPLE_LIST}"

echo "    Filtered ${SAMPLE_COUNT} samples (${MISSING} missing)"
echo ""

if [ "${SAMPLE_COUNT}" -lt 2 ]; then
    echo "ERROR: Need at least 2 samples to merge; got ${SAMPLE_COUNT}."
    exit 1
fi

# ============================================================================
# STEP 2: Merge list
# ============================================================================
echo ">>> Step 2: Creating merge list..."
VCF_LIST="${MERGE_DIR}/vcf_list.txt"
ls "${FILTERED_DIR}"/*.pass.norm.vcf.gz > "${VCF_LIST}"
echo "    $(wc -l < "${VCF_LIST}") VCFs to merge"
echo ""

# ============================================================================
# STEP 3: Merge
# ============================================================================
echo ">>> Step 3: Merging all samples..."
MERGED_VCF="${MERGE_DIR}/all_samples_merged.vcf.gz"

bcftools merge \
    --file-list "${VCF_LIST}" \
    --threads "${CPUS}" \
    --merge both \
    -Oz -o "${MERGED_VCF}"

echo ">>> Indexing merged VCF..."
bcftools index -t "${MERGED_VCF}"

# ============================================================================
# STATS
# ============================================================================
echo ""
echo ">>> Merged VCF stats:"
echo "    File: ${MERGED_VCF}"
echo "    Size: $(du -h "${MERGED_VCF}" | cut -f1)"

TOTAL=$(bcftools view -H "${MERGED_VCF}" | wc -l)
echo "    Total variant sites: ${TOTAL}"

SAMPLES_IN_VCF=$(bcftools query -l "${MERGED_VCF}" | wc -l)
echo "    Samples in VCF: ${SAMPLES_IN_VCF}"

echo ""
echo "    Variants per chromosome (top 5):"
bcftools view -H "${MERGED_VCF}" | awk '{print $1}' | sort | uniq -c | sort -rn | head -5

echo ""
echo "======================================================================"
echo "PHASE 4 COMPLETE — $(date)"
echo "======================================================================"
echo ""
echo "Merged VCF: ${MERGED_VCF}"
echo ""
echo "NEXT: bash submit.sh build   # or: sbatch 05_build_pangenome.sh"
echo "======================================================================"
