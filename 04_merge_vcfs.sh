#!/bin/bash
#SBATCH --job-name=merge_vcfs
#SBATCH --account=pawsey1276
#SBATCH --partition=work
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=128G
#SBATCH --time=24:00:00
#SBATCH --output=logs/merge_vcfs_%j.out
#SBATCH --error=logs/merge_vcfs_%j.err

###############################################################################
# PHASE 4: Merge per-sample VCFs into a single multi-sample VCF
#
# Steps:
#   1. Filter each sample to PASS-only variants
#   2. Normalize variants (left-align, split multi-allelic)
#   3. Index each filtered VCF
#   4. Merge all 189 into one multi-sample VCF
#
# INPUT (read-only):
#   /scratch/pawsey1276/cdoamaral/KT-pangenome/variant_calls/*/merge_output.vcf.gz
#
# OUTPUT:
#   /scratch/pawsey1276/cdoamaral/KT-pangenome/merged_vcf/all_samples_merged.vcf.gz
#
###############################################################################

set -euo pipefail

# ============================================================================
# PATHS
# ============================================================================
WORK_DIR="/scratch/pawsey1276/cdoamaral/KT-pangenome"
REF_FASTA="${WORK_DIR}/reference/GRCh38_no_alt.fa"
VCALL_DIR="${WORK_DIR}/variant_calls"
MERGE_DIR="${WORK_DIR}/merged_vcf"
FILTERED_DIR="${MERGE_DIR}/filtered_per_sample"

mkdir -p "${FILTERED_DIR}" "${MERGE_DIR}"

# ============================================================================
# LOAD MODULES
# ============================================================================
module load bcftools/1.15--haf5b3da_0
module load samtools/1.15--h3843a85_0

echo "======================================================================"
echo "PHASE 4: Merge VCFs"
echo "======================================================================"
echo "Start: $(date)"
echo ""

# ============================================================================
# STEP 1: Filter and normalize each sample VCF
# ============================================================================
echo ">>> Step 1: Filtering PASS variants and normalizing per sample..."

SAMPLE_COUNT=0
for sample_dir in "${VCALL_DIR}"/KT-*/; do
    SAMPLE_ID=$(basename "${sample_dir}")
    INPUT_VCF="${sample_dir}/merge_output.vcf.gz"
    FILTERED_VCF="${FILTERED_DIR}/${SAMPLE_ID}.pass.norm.vcf.gz"

    if [ ! -f "${INPUT_VCF}" ]; then
        echo "  WARNING: No VCF for ${SAMPLE_ID} — skipping"
        continue
    fi

    if [ -f "${FILTERED_VCF}" ] && [ -f "${FILTERED_VCF}.tbi" ]; then
        SAMPLE_COUNT=$((SAMPLE_COUNT + 1))
        continue
    fi

    echo "  Processing ${SAMPLE_ID}..."

    # Filter to PASS, normalize, compress, index
    bcftools view -f PASS "${INPUT_VCF}" | \
    bcftools norm -f "${REF_FASTA}" -m -both | \
    bcftools sort -Oz -o "${FILTERED_VCF}"

    bcftools index -t "${FILTERED_VCF}"

    SAMPLE_COUNT=$((SAMPLE_COUNT + 1))
done

echo "  Filtered ${SAMPLE_COUNT} samples"
echo ""

# ============================================================================
# STEP 2: Create list of VCFs to merge
# ============================================================================
echo ">>> Step 2: Creating merge list..."

VCF_LIST="${MERGE_DIR}/vcf_list.txt"
ls "${FILTERED_DIR}"/*.pass.norm.vcf.gz > "${VCF_LIST}"
echo "  $(wc -l < "${VCF_LIST}") VCFs to merge"
echo ""

# ============================================================================
# STEP 3: Merge all samples
# ============================================================================
echo ">>> Step 3: Merging all samples..."

MERGED_VCF="${MERGE_DIR}/all_samples_merged.vcf.gz"

bcftools merge \
    --file-list "${VCF_LIST}" \
    --threads 16 \
    --merge both \
    -Oz -o "${MERGED_VCF}"

echo ">>> Indexing merged VCF..."
bcftools index -t "${MERGED_VCF}"

# ============================================================================
# STATS
# ============================================================================
echo ""
echo ">>> Merged VCF stats:"
echo "  File: ${MERGED_VCF}"
echo "  Size: $(du -h "${MERGED_VCF}" | cut -f1)"

TOTAL=$(bcftools view -H "${MERGED_VCF}" | wc -l)
echo "  Total variant sites: ${TOTAL}"

SAMPLES_IN_VCF=$(bcftools query -l "${MERGED_VCF}" | wc -l)
echo "  Samples in VCF: ${SAMPLES_IN_VCF}"

echo ""
echo "  Variants per chromosome (top 5):"
bcftools view -H "${MERGED_VCF}" | awk '{print $1}' | sort | uniq -c | sort -rn | head -5

echo ""
echo "======================================================================"
echo "PHASE 4 COMPLETE — $(date)"
echo "======================================================================"
echo ""
echo "Merged VCF: ${MERGED_VCF}"
echo ""
echo "NEXT: Build pangenome with vg autoindex"
echo "  sbatch 05_build_pangenome.sh"
echo "======================================================================"
