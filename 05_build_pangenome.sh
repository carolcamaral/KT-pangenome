#!/bin/bash
#SBATCH --job-name=build_pangenome
#SBATCH --account=pawsey1276
#SBATCH --partition=work
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=32
#SBATCH --mem=230G
#SBATCH --time=24:00:00
#SBATCH --output=logs/build_pangenome_%j.out
#SBATCH --error=logs/build_pangenome_%j.err

###############################################################################
# PHASE 5: Build pangenome variation graph with vg
#
# Uses vg autoindex to construct the graph and all indexes needed for
# mapping with vg giraffe in a single step.
#
# INPUT:
#   - Merged VCF: merged_vcf/all_samples_merged.vcf.gz
#   - Reference:  reference/GRCh38_no_alt.fa
#
# OUTPUT:
#   - /scratch/pawsey1276/cdoamaral/KT-pangenome/pangenome/kt_pangenome.giraffe.gbz
#   - /scratch/pawsey1276/cdoamaral/KT-pangenome/pangenome/kt_pangenome.dist
#   - /scratch/pawsey1276/cdoamaral/KT-pangenome/pangenome/kt_pangenome.min
#
###############################################################################

set -euo pipefail

# ============================================================================
# PATHS
# ============================================================================
WORK_DIR="/scratch/pawsey1276/cdoamaral/KT-pangenome"
REF_FASTA="${WORK_DIR}/reference/GRCh38_no_alt.fa"
MERGED_VCF="${WORK_DIR}/merged_vcf/all_samples_merged.vcf.gz"
PANGENOME_DIR="${WORK_DIR}/pangenome"
PREFIX="${PANGENOME_DIR}/kt_pangenome"

# vg autoindex needs a temp directory with lots of space
TEMP_DIR="${WORK_DIR}/pangenome/tmp"

mkdir -p "${PANGENOME_DIR}" "${TEMP_DIR}"

# ============================================================================
# LOAD MODULES
# ============================================================================
module use /software/projects/pawsey1276/modulefiles
module load vg/1.72.0
module load samtools/1.15--h3843a85_0
module load bcftools/1.15--haf5b3da_0

echo "======================================================================"
echo "PHASE 5: Build Pangenome"
echo "======================================================================"
echo "Reference: ${REF_FASTA}"
echo "VCF:       ${MERGED_VCF}"
echo "Output:    ${PREFIX}.*"
echo "Threads:   ${SLURM_CPUS_PER_TASK}"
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
# BUILD PANGENOME WITH VG AUTOINDEX
# ============================================================================
# vg autoindex --workflow giraffe builds:
#   - .giraffe.gbz  : the GBZ graph (compressed graph + haplotypes)
#   - .dist          : distance index (for clustering seeds)
#   - .min           : minimizer index (for fast seed finding)
#
# These three files are everything needed for vg giraffe mapping.
#
# --tmp-dir    : temp space for intermediate files (can be very large)
# --threads    : parallelism
# ============================================================================

echo ">>> Running vg autoindex (this may take many hours)..."
echo ">>> Building giraffe workflow indexes..."
echo ""

vg autoindex \
    --workflow giraffe \
    --ref-fasta "${REF_FASTA}" \
    --vcf "${MERGED_VCF}" \
    --prefix "${PREFIX}" \
    --tmp-dir "${TEMP_DIR}" \
    --threads "${SLURM_CPUS_PER_TASK}"

echo ""
echo ">>> vg autoindex complete"

# ============================================================================
# VERIFY OUTPUTS
# ============================================================================
echo ""
echo ">>> Checking outputs..."

EXPECTED_FILES=("${PREFIX}.giraffe.gbz" "${PREFIX}.dist" "${PREFIX}.min")
ALL_OK=true

for f in "${EXPECTED_FILES[@]}"; do
    if [ -f "$f" ]; then
        echo "  ✓ $(basename $f) ($(du -h "$f" | cut -f1))"
    else
        echo "  ✗ $(basename $f) MISSING"
        ALL_OK=false
    fi
done

# ============================================================================
# GRAPH STATS
# ============================================================================
if [ "$ALL_OK" = true ]; then
    echo ""
    echo ">>> Pangenome graph stats:"
    vg stats -z "${PREFIX}.giraffe.gbz"

    echo ""
    echo ">>> Format check:"
    vg stats -F "${PREFIX}.giraffe.gbz"
fi

# ============================================================================
# CLEANUP TEMP
# ============================================================================
echo ""
echo ">>> Cleaning up temp directory..."
rm -rf "${TEMP_DIR}"

# ============================================================================
# SUMMARY
# ============================================================================
echo ""
echo "======================================================================"
echo "PHASE 5 COMPLETE — $(date)"
echo "======================================================================"
echo ""
echo "PANGENOME FILES:"
for f in "${EXPECTED_FILES[@]}"; do
    [ -f "$f" ] && echo "  $f ($(du -h "$f" | cut -f1))"
done
echo ""
echo "TO MAP READS WITH GIRAFFE:"
echo "  vg giraffe -Z ${PREFIX}.giraffe.gbz -f reads.fastq.gz -o BAM > aligned.bam"
echo ""
echo "TO VIEW GRAPH STATS:"
echo "  vg stats -z ${PREFIX}.giraffe.gbz"
echo ""
echo "======================================================================"
