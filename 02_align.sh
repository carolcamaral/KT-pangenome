#!/bin/bash
#SBATCH --job-name=align_ont
#SBATCH --account=pawsey1276
#SBATCH --partition=work
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=12:00:00
#SBATCH --array=1-189%20
#SBATCH --output=logs/align_%A_%a.out
#SBATCH --error=logs/align_%A_%a.err

###############################################################################
# PHASE 2: Align ONT reads with minimap2
#
# - One array task per sample (189 total, max 20 concurrent)
# - minimap2 → samtools sort → sorted BAM + index
# - Basic alignment stats logged per sample
#
# INPUT (read-only):
#   /scratch/pawsey1276/Projects/1457s2_KT_FASTQ/KT-*_DNA_FASTQ.fastq.gz
#
# OUTPUT:
#   /scratch/pawsey1276/cdoamaral/KT-pangenome/alignments/{SAMPLE_ID}.sorted.bam
#   /scratch/pawsey1276/cdoamaral/KT-pangenome/alignments/{SAMPLE_ID}.sorted.bam.bai
#   /scratch/pawsey1276/cdoamaral/KT-pangenome/alignments/stats/{SAMPLE_ID}.flagstat.txt
#
# BEFORE SUBMITTING:
#   1. Generate sample list:
#        ls /scratch/pawsey1276/Projects/1457s2_KT_FASTQ/KT-*_DNA_FASTQ.fastq.gz \
#          > /scratch/pawsey1276/cdoamaral/KT-pangenome/sample_list.txt
#   2. Make sure directories exist:
#        mkdir -p /scratch/pawsey1276/cdoamaral/KT-pangenome/{alignments/stats,logs}
#   3. Load/check modules:
#        module load minimap2 samtools
#   4. Submit:
#        sbatch 02_align.sh
#
###############################################################################

set -euo pipefail

# ============================================================================
# PATHS
# ============================================================================
# INPUT — read only
FASTQ_DIR="/scratch/pawsey1276/Projects/1457s2_KT_FASTQ"

# OUTPUT — all new files here
WORK_DIR="/scratch/pawsey1276/cdoamaral/KT-pangenome"
REF_FASTA="${WORK_DIR}/reference/GRCh38_no_alt.fa"
ALIGN_DIR="${WORK_DIR}/alignments"
STATS_DIR="${ALIGN_DIR}/stats"
SAMPLE_LIST="${WORK_DIR}/sample_list.txt"

# ============================================================================
# LOAD TOOLS
# ============================================================================
# minimap2: local install (no module available on Setonix)
export PATH="/scratch/pawsey1276/cdoamaral/KT-pangenome/tools/minimap2-2.28_x64-linux:$PATH"

# samtools: container module on Setonix
module load samtools/1.15--h3843a85_0 2>/dev/null || true

# Verify tools
for tool in minimap2 samtools; do
    if ! command -v $tool &>/dev/null; then
        echo "ERROR: ${tool} not found. Load module or install first."
        exit 1
    fi
done

# ============================================================================
# GET THIS TASK'S SAMPLE
# ============================================================================
if [ ! -f "${SAMPLE_LIST}" ]; then
    echo "ERROR: sample_list.txt not found at ${SAMPLE_LIST}"
    echo "Generate it first:"
    echo "  ls ${FASTQ_DIR}/KT-*_DNA_FASTQ.fastq.gz > ${SAMPLE_LIST}"
    exit 1
fi

FASTQ=$(sed -n "${SLURM_ARRAY_TASK_ID}p" "${SAMPLE_LIST}")

if [ -z "${FASTQ}" ] || [ ! -f "${FASTQ}" ]; then
    echo "ERROR: No valid FASTQ for array task ${SLURM_ARRAY_TASK_ID}"
    exit 1
fi

SAMPLE_ID=$(basename "${FASTQ}" _DNA_FASTQ.fastq.gz)
BAM_OUT="${ALIGN_DIR}/${SAMPLE_ID}.sorted.bam"

echo "======================================================================"
echo "ALIGNMENT: ${SAMPLE_ID} (task ${SLURM_ARRAY_TASK_ID}/189)"
echo "======================================================================"
echo "Input:     ${FASTQ} ($(du -h "${FASTQ}" | cut -f1))"
echo "Output:    ${BAM_OUT}"
echo "Reference: ${REF_FASTA}"
echo "Threads:   ${SLURM_CPUS_PER_TASK}"
echo "Start:     $(date)"
echo ""

# ============================================================================
# SKIP IF ALREADY DONE
# ============================================================================
if [ -f "${BAM_OUT}" ] && [ -f "${BAM_OUT}.bai" ] && [ -f "${STATS_DIR}/${SAMPLE_ID}.flagstat.txt" ]; then
    echo ">>> Already completed — BAM, index, and stats all exist. Skipping."
    exit 0
fi

# ============================================================================
# ALIGN WITH MINIMAP2
# ============================================================================
# -a          : output SAM
# -x map-ont  : ONT preset (appropriate for standard ONT reads)
# -t          : threads
# --MD        : include MD tag (useful for variant calling)
# -Y          : use soft clipping for supplementary alignments
# -R          : read group (needed for variant callers)
#
# Pipe directly to samtools sort to avoid huge intermediate SAM files
# ============================================================================

mkdir -p "${ALIGN_DIR}" "${STATS_DIR}"

echo ">>> Running minimap2 + samtools sort..."

minimap2 \
    -a \
    -x map-ont \
    -t "${SLURM_CPUS_PER_TASK}" \
    --MD \
    -Y \
    -R "@RG\tID:${SAMPLE_ID}\tSM:${SAMPLE_ID}\tPL:ONT\tLB:${SAMPLE_ID}" \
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
# ALIGNMENT STATS
# ============================================================================
echo ">>> Computing alignment stats..."

samtools flagstat "${BAM_OUT}" > "${STATS_DIR}/${SAMPLE_ID}.flagstat.txt"
samtools stats "${BAM_OUT}" | grep "^SN" > "${STATS_DIR}/${SAMPLE_ID}.stats.txt"

# Quick coverage estimate (reads mapped * average length / genome size)
MAPPED=$(grep "reads mapped:" "${STATS_DIR}/${SAMPLE_ID}.stats.txt" | head -1 | awk '{print $NF}')
AVG_LEN=$(grep "average length:" "${STATS_DIR}/${SAMPLE_ID}.stats.txt" | awk '{print $NF}')
GENOME_SIZE=3100000000
if [ -n "${MAPPED}" ] && [ -n "${AVG_LEN}" ] && [ "${MAPPED}" -gt 0 ]; then
    COVERAGE=$(echo "scale=1; ${MAPPED} * ${AVG_LEN} / ${GENOME_SIZE}" | bc)
    echo "  Estimated coverage: ${COVERAGE}x" | tee "${STATS_DIR}/${SAMPLE_ID}.coverage.txt"
fi

echo ""
echo ">>> Flagstat summary:"
cat "${STATS_DIR}/${SAMPLE_ID}.flagstat.txt"

echo ""
echo "======================================================================"
echo "ALIGNMENT COMPLETE: ${SAMPLE_ID}"
echo "End: $(date)"
echo "BAM size: $(du -h "${BAM_OUT}" | cut -f1)"
echo "======================================================================"
