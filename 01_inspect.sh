#!/bin/bash
###############################################################################
# STEP 1: Inspect FASTQ inputs and set up reference
#
# Run interactively (adjust salloc flags for your site):
#   salloc --account=${SLURM_ACCOUNT} --partition=${SLURM_PARTITION} \
#          --cpus-per-task=4 --mem=16G --time=01:00:00
#   bash 01_inspect.sh
#
# Reads config.sh for all paths / patterns. Edit config.sh first.
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

mkdir -p "${REF_DIR}" "${QC_DIR}" "${LOG_DIR}"

echo "======================================================================"
echo "PIPELINE — Step 1: Inspect & Setup"
echo "======================================================================"
echo "Project:        ${PROJECT_NAME}"
echo "FASTQ dir:      ${FASTQ_DIR}  (read-only)"
echo "Working dir:    ${WORK_DIR}"
echo "Sample glob:    ${SAMPLE_GLOB}"
echo "Platform:       ${PLATFORM}"
echo "Date:           $(date)"
echo ""

# ============================================================================
# 1. DOWNLOAD / VERIFY REFERENCE
# ============================================================================
if [ ! -f "${REF_FASTA}" ]; then
    if [ -z "${REF_URL}" ]; then
        echo "ERROR: Reference not found at ${REF_FASTA} and REF_URL is empty."
        echo "Either provide the reference yourself or set REF_URL in config.sh."
        exit 1
    fi
    echo ">>> Downloading reference..."
    cd "${REF_DIR}"
    TMP_NAME="reference.download"
    wget -q --show-progress "${REF_URL}" -O "${TMP_NAME}"

    # Decompress if gzipped
    if file "${TMP_NAME}" | grep -q gzip; then
        echo ">>> Decompressing..."
        mv "${TMP_NAME}" "${TMP_NAME}.gz"
        gunzip "${TMP_NAME}.gz"
    fi
    mv "${TMP_NAME}" "${REF_FASTA}"

    echo ">>> Indexing with samtools faidx..."
    [ -n "${MODULE_SAMTOOLS}" ] && module load "${MODULE_SAMTOOLS}" 2>/dev/null || true
    samtools faidx "${REF_FASTA}"
    echo ">>> Reference ready: ${REF_FASTA}"
else
    echo ">>> Reference already exists: ${REF_FASTA}"
    if [ ! -f "${REF_FASTA}.fai" ]; then
        echo ">>> Index missing — building..."
        [ -n "${MODULE_SAMTOOLS}" ] && module load "${MODULE_SAMTOOLS}" 2>/dev/null || true
        samtools faidx "${REF_FASTA}"
    fi
fi

# ============================================================================
# 2. DISCOVER SAMPLES
# ============================================================================
echo ""
echo "======================================================================"
echo "DISCOVERING SAMPLES"
echo "======================================================================"

# Use find so SAMPLE_GLOB is interpreted consistently
mapfile -t ALL_FASTQ < <(find "${FASTQ_DIR}" -maxdepth 1 -type f -name "${SAMPLE_GLOB}" | sort)
TOTAL_SAMPLES=${#ALL_FASTQ[@]}

if [ "${TOTAL_SAMPLES}" -eq 0 ]; then
    echo "ERROR: No files matching '${SAMPLE_GLOB}' found in ${FASTQ_DIR}"
    exit 1
fi

echo "Found ${TOTAL_SAMPLES} files matching '${SAMPLE_GLOB}'"
echo ""
echo "Example sample IDs (first 3):"
for fq in "${ALL_FASTQ[@]:0:3}"; do
    SID=$(derive_sample_id "${fq}")
    echo "  ${fq}  ->  ${SID}"
done
echo ""

# ============================================================================
# 3. INSPECT UP TO 5 RANDOM SAMPLES
# ============================================================================
echo "======================================================================"
echo "INSPECTING UP TO 5 RANDOM SAMPLES"
echo "======================================================================"

REPORT="${QC_DIR}/platform_check.txt"
NUM_INSPECT=$(( TOTAL_SAMPLES < 5 ? TOTAL_SAMPLES : 5 ))

{
    echo "=== Read Inspection Report ==="
    echo "Date: $(date)"
    echo "Total FASTQ files: ${TOTAL_SAMPLES}"
    echo "Total size: $(du -sh "${FASTQ_DIR}" | cut -f1)"
    echo "Glob pattern: ${SAMPLE_GLOB}"
    echo ""
} > "${REPORT}"

# Shuffle and pick NUM_INSPECT
SAMPLES=($(printf '%s\n' "${ALL_FASTQ[@]}" | shuf -n "${NUM_INSPECT}"))

for fq in "${SAMPLES[@]}"; do
    BASENAME=$(basename "$fq")
    FILESIZE=$(du -h "$fq" | cut -f1)
    SID=$(derive_sample_id "${fq}")
    {
        echo "--- ${BASENAME} (${FILESIZE})  [sample_id=${SID}] ---"
        echo ""
    } | tee -a "${REPORT}"

    echo "  Read length stats (first 1000 reads):" | tee -a "${REPORT}"
    zcat "$fq" 2>/dev/null | head -n 4000 | awk 'NR%4==2 {print length($0)}' | \
        sort -n | awk '
            BEGIN {n=0; sum=0}
            {a[n++]=$1; sum+=$1}
            END {
                if(n>0) {
                    printf "    Count:  %d reads\n", n
                    printf "    Min:    %d bp\n", a[0]
                    printf "    Max:    %d bp\n", a[n-1]
                    printf "    Mean:   %.0f bp\n", sum/n
                    printf "    Median: %d bp\n", a[int(n/2)]
                    printf "\n"
                    if(a[int(n/2)] > 500 && a[n-1] > 5000)
                        print "    >>> VERDICT: long-read (ONT or PacBio)"
                    else if(a[0]==a[n-1])
                        print "    >>> VERDICT: fixed-length (ILLUMINA?)"
                    else
                        print "    >>> VERDICT: mixed / inspect manually"
                }
            }' | tee -a "${REPORT}"

    echo "" | tee -a "${REPORT}"
    echo "  First read header:" | tee -a "${REPORT}"
    zcat "$fq" 2>/dev/null | head -n 1 | tee -a "${REPORT}"
    echo "" | tee -a "${REPORT}"
    echo "" | tee -a "${REPORT}"
done

# ============================================================================
# SUMMARY
# ============================================================================
echo ""
echo "======================================================================"
echo "STEP 1 COMPLETE"
echo "======================================================================"
echo ""
echo "Full report: ${REPORT}"
echo ""
echo "NEXT:"
echo "  1. Check the inspection report matches your expected platform (${PLATFORM})"
echo "  2. Run: bash 02_prep.sh      # generates sample_list.txt"
echo "  3. Then: sbatch 02_align.sh"
echo "======================================================================"
