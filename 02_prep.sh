#!/bin/bash
###############################################################################
# Run this BEFORE submitting 02_align.sh
# Sets up directories, generates sample list, checks tools
###############################################################################

set -euo pipefail

WORK_DIR="/scratch/pawsey1276/cdoamaral/KT-pangenome"
FASTQ_DIR="/scratch/pawsey1276/Projects/1457s2_KT_FASTQ"

echo ">>> Creating directories..."
mkdir -p "${WORK_DIR}"/{alignments/stats,logs}

echo ">>> Generating sample list..."
ls "${FASTQ_DIR}"/KT-*_DNA_FASTQ.fastq.gz > "${WORK_DIR}/sample_list.txt"
NSAMPLES=$(wc -l < "${WORK_DIR}/sample_list.txt")
echo "  Found ${NSAMPLES} samples"

echo ""
echo ">>> Checking reference..."
REF="${WORK_DIR}/reference/GRCh38_no_alt.fa"
if [ -f "${REF}" ] && [ -f "${REF}.fai" ]; then
    echo "  ✓ Reference FASTA and index exist"
else
    echo "  ✗ Reference or index missing — run 01_inspect.sh first"
    exit 1
fi

echo ""
echo ">>> Checking tools..."
module load minimap2 2>/dev/null || true
module load samtools 2>/dev/null || true

for tool in minimap2 samtools bc; do
    if command -v $tool &>/dev/null; then
        echo "  ✓ ${tool}: $(which $tool)"
    else
        echo "  ✗ ${tool}: NOT FOUND"
    fi
done

echo ""
echo ">>> Checking SLURM array range matches sample count..."
echo "  Samples: ${NSAMPLES}"
echo "  Make sure 02_align.sh has: #SBATCH --array=1-${NSAMPLES}%20"

if [ "${NSAMPLES}" -ne 189 ]; then
    echo ""
    echo "  ⚠ WARNING: expected 189 samples but found ${NSAMPLES}"
    echo "  Update the --array line in 02_align.sh accordingly"
fi

echo ""
echo "======================================================================"
echo "READY TO SUBMIT"
echo "======================================================================"
echo ""
echo "  sbatch 02_align.sh"
echo ""
echo "  Monitor with:"
echo "    squeue -u \$USER"
echo "    sacct -j <JOB_ID> --format=JobID,JobName,State,Elapsed,MaxRSS"
echo ""
echo "  Estimated wall time: ~6-12 hours per sample (depends on file size)"
echo "  With 20 concurrent tasks, all 189 should complete in ~1-3 days"
echo "======================================================================"
