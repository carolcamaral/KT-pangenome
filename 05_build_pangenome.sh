#!/bin/bash
#SBATCH --job-name=build_pangenome
#SBATCH --ntasks=1
#SBATCH --output=logs/build_pangenome_%j.out
#SBATCH --error=logs/build_pangenome_%j.err
#
# Submit via:  bash submit.sh build
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

MERGED_VCF="${MERGE_DIR}/all_samples_merged.vcf.gz"
TEMP_DIR="${PANGENOME_DIR}/tmp"
mkdir -p "${PANGENOME_DIR}" "${TEMP_DIR}"

# ============================================================================
# LOAD MODULES
# ============================================================================
[ -n "${MODULE_USE_PATH}" ]  && module use "${MODULE_USE_PATH}"
[ -n "${MODULE_VG}" ]        && module load "${MODULE_VG}"        2>/dev/null || true
[ -n "${MODULE_SAMTOOLS}" ]  && module load "${MODULE_SAMTOOLS}"  2>/dev/null || true
[ -n "${MODULE_BCFTOOLS}" ]  && module load "${MODULE_BCFTOOLS}"  2>/dev/null || true

CPUS="${SLURM_CPUS_PER_TASK:-${BUILD_CPUS}}"

echo "======================================================================"
echo "PHASE 5: Build Pangenome"
echo "======================================================================"
echo "Project:   ${PROJECT_NAME}"
echo "Reference: ${REF_FASTA}"
echo "VCF:       ${MERGED_VCF}"
echo "Output:    ${PANGENOME_PREFIX}.*"
echo "Threads:   ${CPUS}"
echo "Start:     $(date)"
echo ""

# ============================================================================
# VERIFY INPUTS
# ============================================================================
for f in "${REF_FASTA}" "${MERGED_VCF}" "${MERGED_VCF}.tbi"; do
    if [ ! -f "$f" ]; then
        echo "ERROR: Missing input: $f"
        exit 1
    fi
done
echo ">>> Input checks passed"
echo ""

# ============================================================================
# BUILD
# ============================================================================
echo ">>> Running vg autoindex (this may take many hours)..."
echo ""

vg autoindex \
    --workflow giraffe \
    --ref-fasta "${REF_FASTA}" \
    --vcf       "${MERGED_VCF}" \
    --prefix    "${PANGENOME_PREFIX}" \
    --tmp-dir   "${TEMP_DIR}" \
    --threads   "${CPUS}"

echo ""
echo ">>> vg autoindex complete"

# ============================================================================
# VERIFY
# ============================================================================
echo ""
echo ">>> Checking outputs..."
EXPECTED=("${PANGENOME_PREFIX}.giraffe.gbz" "${PANGENOME_PREFIX}.dist" "${PANGENOME_PREFIX}.min")
ALL_OK=true
for f in "${EXPECTED[@]}"; do
    if [ -f "$f" ]; then
        echo "    ✓ $(basename $f) ($(du -h "$f" | cut -f1))"
    else
        echo "    ✗ $(basename $f) MISSING"
        ALL_OK=false
    fi
done

if [ "$ALL_OK" = true ]; then
    echo ""
    echo ">>> Pangenome graph stats:"
    vg stats -z "${PANGENOME_PREFIX}.giraffe.gbz"
    echo ""
    echo ">>> Format check:"
    vg stats -F "${PANGENOME_PREFIX}.giraffe.gbz"
fi

echo ""
echo ">>> Cleaning up temp directory..."
rm -rf "${TEMP_DIR}"

echo ""
echo "======================================================================"
echo "PHASE 5 COMPLETE — $(date)"
echo "======================================================================"
echo ""
echo "PANGENOME FILES:"
for f in "${EXPECTED[@]}"; do
    [ -f "$f" ] && echo "    $f ($(du -h "$f" | cut -f1))"
done
echo ""
echo "MAP READS WITH GIRAFFE:"
echo "    vg giraffe -Z ${PANGENOME_PREFIX}.giraffe.gbz -f reads.fastq.gz -o BAM > aligned.bam"
echo ""
echo "======================================================================"
