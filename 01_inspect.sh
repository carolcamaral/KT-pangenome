#!/bin/bash
###############################################################################
# STEP 1: Quick inspect — confirm ONT + download reference
#
# Run interactively:
#   salloc --account=pawsey1276 --partition=work --cpus-per-task=4 --mem=16G --time=01:00:00
#   bash 01_inspect.sh
#
# INPUT (read-only):
#   /scratch/pawsey1276/Projects/1457s2_KT_FASTQ/
#
# OUTPUT (all new files go here):
#   /scratch/pawsey1276/cdoamaral/KT-pangenome/
#
###############################################################################

set -euo pipefail

# ============================================================================
# PATHS
# ============================================================================
# INPUT — read only, never modified
FASTQ_DIR="/scratch/pawsey1276/Projects/1457s2_KT_FASTQ"

# OUTPUT — everything new goes here
WORK_DIR="/scratch/pawsey1276/cdoamaral/KT-pangenome"
REF_DIR="${WORK_DIR}/reference"
QC_DIR="${WORK_DIR}/qc"

mkdir -p "${REF_DIR}" "${QC_DIR}"

echo "======================================================================"
echo "PANGENOME PIPELINE — Step 1: Inspect & Setup"
echo "======================================================================"
echo "Input FASTQ dir (read-only): ${FASTQ_DIR}"
echo "Working directory:           ${WORK_DIR}"
echo "Date: $(date)"
echo ""

# ============================================================================
# 1. DOWNLOAD GRCh38 REFERENCE
# ============================================================================
REF_FASTA="${REF_DIR}/GRCh38_no_alt.fa"

if [ ! -f "${REF_FASTA}" ]; then
    echo ">>> Downloading GRCh38 no-alt analysis set..."
    cd "${REF_DIR}"
    wget -q --show-progress \
        "https://ftp.ncbi.nlm.nih.gov/genomes/all/GCA/000/001/405/GCA_000001405.15_GRCh38/seqs_for_alignment_pipelines.ucsc_ids/GCA_000001405.15_GRCh38_no_alt_analysis_set.fna.gz" \
        -O GRCh38_no_alt.fa.gz

    echo ">>> Decompressing..."
    gunzip GRCh38_no_alt.fa.gz

    echo ">>> Indexing with samtools faidx..."
    samtools faidx "${REF_FASTA}"

    echo ">>> Reference ready: ${REF_FASTA}"
else
    echo ">>> Reference already exists: ${REF_FASTA}"
fi

# ============================================================================
# 2. INSPECT 5 RANDOM SAMPLES
# ============================================================================
echo ""
echo "======================================================================"
echo "INSPECTING 5 RANDOM SAMPLES"
echo "======================================================================"

REPORT="${QC_DIR}/platform_check.txt"
TOTAL_SAMPLES=$(ls "${FASTQ_DIR}"/KT-*_DNA_FASTQ.fastq.gz 2>/dev/null | wc -l)

{
    echo "=== Read Inspection Report ==="
    echo "Date: $(date)"
    echo "Total FASTQ files: ${TOTAL_SAMPLES}"
    echo "Total size: $(du -sh ${FASTQ_DIR} | cut -f1)"
    echo ""
} > "${REPORT}"

# Pick 5 random samples
SAMPLES=($(ls "${FASTQ_DIR}"/KT-*_DNA_FASTQ.fastq.gz | shuf -n 5))

for fq in "${SAMPLES[@]}"; do
    BASENAME=$(basename "$fq")
    FILESIZE=$(du -h "$fq" | cut -f1)

    {
        echo "--- ${BASENAME} (${FILESIZE}) ---"
        echo ""
    } | tee -a "${REPORT}"

    # Read length stats from first 1000 reads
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
                    print "    >>> VERDICT: ONT (long, variable-length reads)"
                else if(a[0]==a[n-1])
                    print "    >>> VERDICT: ILLUMINA (fixed-length reads)"
                else if(a[int(n/2)] > 200 && a[int(n/2)] < 800)
                    print "    >>> VERDICT: POSSIBLY ONT (shorter reads) or AMPLICON"
                else
                    print "    >>> VERDICT: UNCLEAR — inspect manually"
            }
        }' | tee -a "${REPORT}"

    # First read header (ONT headers often contain runid, ch, start_time)
    echo "" | tee -a "${REPORT}"
    echo "  First read header:" | tee -a "${REPORT}"
    zcat "$fq" 2>/dev/null | head -n 1 | tee -a "${REPORT}"
    echo "" | tee -a "${REPORT}"
    echo "" | tee -a "${REPORT}"
done

# ============================================================================
# 3. ALSO CHECK THE EXISTING VCF
# ============================================================================
echo "======================================================================"
echo "CHECKING EXISTING VCF"
echo "======================================================================"

VCF="/scratch/pawsey1276/Projects/GRCh38_1000G_MAF0.01_GeneFiltered_NoChr.vcf"

if [ -f "${VCF}" ]; then
    {
        echo "=== VCF Inspection ==="
        echo "File: ${VCF}"
        echo "Size: $(du -h "${VCF}" | cut -f1)"
        echo ""
        echo "First 5 header lines:"
    } | tee -a "${REPORT}"
    grep "^#" "${VCF}" | head -n 5 | tee -a "${REPORT}"

    echo "" | tee -a "${REPORT}"
    echo "First 3 data lines (showing CHROM, POS, REF, ALT):" | tee -a "${REPORT}"
    grep -v "^#" "${VCF}" | head -n 3 | awk '{print "  "$1, $2, $4, $5}' | tee -a "${REPORT}"

    echo "" | tee -a "${REPORT}"
    echo "Chromosome naming convention:" | tee -a "${REPORT}"
    grep -v "^#" "${VCF}" | head -n 1 | awk '{
        if($1 ~ /^chr/) print "  Uses chr prefix (chr1, chr2, ...)"
        else print "  No chr prefix (1, 2, ...)"
    }' | tee -a "${REPORT}"

    echo "" | tee -a "${REPORT}"
    echo "Number of variants:" | tee -a "${REPORT}"
    echo "  $(grep -cv "^#" "${VCF}") variants" | tee -a "${REPORT}"

    echo "" | tee -a "${REPORT}"
    echo "Number of samples in VCF:" | tee -a "${REPORT}"
    grep "^#CHROM" "${VCF}" | awk '{print "  " NF-9 " samples"}' | tee -a "${REPORT}"
else
    echo "WARNING: VCF not found at ${VCF}" | tee -a "${REPORT}"
fi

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
echo "Check the output above, then:"
echo "  - If ONT confirmed → proceed to Phase 2 (alignment with minimap2)"
echo "  - If Illumina → let me know, pipeline tools will change"
echo "  - Note the VCF chromosome naming — we'll need to harmonise with the reference"
echo "======================================================================"
