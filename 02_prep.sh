#!/bin/bash
###############################################################################
# Run BEFORE submitting 02_align.sh.
# Creates directories, generates sample_list.txt, checks tools.
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

echo ">>> Creating directories..."
mkdir -p "${ALIGN_DIR}" "${STATS_DIR}" "${LOG_DIR}"

echo ">>> Generating sample list from ${FASTQ_DIR}..."
find "${FASTQ_DIR}" -maxdepth 1 -type f -name "${SAMPLE_GLOB}" | sort > "${SAMPLE_LIST}"

NSAMPLES=$(wc -l < "${SAMPLE_LIST}")
echo "    Found ${NSAMPLES} samples matching '${SAMPLE_GLOB}'"

if [ "${NSAMPLES}" -eq 0 ]; then
    echo "ERROR: No matching files found. Check FASTQ_DIR and SAMPLE_GLOB in config.sh"
    exit 1
fi

echo ""
echo ">>> First 3 samples (verify sample ID extraction):"
head -3 "${SAMPLE_LIST}" | while read fq; do
    SID=$(derive_sample_id "${fq}")
    echo "    ${fq}  ->  ${SID}"
done
echo ""

echo ">>> Checking reference..."
if [ -f "${REF_FASTA}" ] && [ -f "${REF_FASTA}.fai" ]; then
    echo "    ✓ Reference FASTA and index exist"
else
    echo "    ✗ Reference or index missing — run 01_inspect.sh first"
    exit 1
fi

echo ""
echo ">>> Checking tools..."
[ -n "${MINIMAP2_BIN_DIR}" ] && export PATH="${MINIMAP2_BIN_DIR}:${PATH}"
[ -n "${MODULE_SAMTOOLS}" ] && module load "${MODULE_SAMTOOLS}" 2>/dev/null || true

for tool in minimap2 samtools bc; do
    if command -v "$tool" &>/dev/null; then
        echo "    ✓ ${tool}: $(command -v $tool)"
    else
        echo "    ✗ ${tool}: NOT FOUND"
    fi
done

echo ""
echo "======================================================================"
echo "READY TO SUBMIT"
echo "======================================================================"
echo ""
echo "  Samples: ${NSAMPLES}"
echo "  Make sure 02_align.sh --array line covers 1-${NSAMPLES}"
echo "  (the script reads N_SAMPLES from config/sample_list, so it adapts automatically)"
echo ""
echo "  sbatch --array=1-${NSAMPLES}%${SLURM_MAX_CONCURRENT} 02_align.sh"
echo ""
echo "  Monitor:"
echo "    squeue -u \$USER"
echo "    sacct -j <JOB_ID> --format=JobID,JobName,State,Elapsed,MaxRSS"
echo "======================================================================"
