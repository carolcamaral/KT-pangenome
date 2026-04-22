#!/bin/bash
###############################################################################
# submit.sh — thin wrapper that sbatch-submits the pipeline steps using
# account / partition / resources / array size taken from config.sh.
#
# Usage:
#   bash submit.sh align
#   bash submit.sh variant_call
#   bash submit.sh merge_vcfs
#   bash submit.sh build
#   bash submit.sh all          # submits the full chain with dependencies
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"

cd "${SCRIPT_DIR}"

if [ ! -f "${SAMPLE_LIST}" ]; then
    echo "ERROR: ${SAMPLE_LIST} not found. Run: bash 02_prep.sh"
    exit 1
fi
N=$(wc -l < "${SAMPLE_LIST}")

submit_align() {
    local dep_flag="${1:-}"
    sbatch ${dep_flag} \
        --account="${SLURM_ACCOUNT}" \
        --partition="${SLURM_PARTITION}" \
        --cpus-per-task="${ALIGN_CPUS}" \
        --mem="${ALIGN_MEM}" \
        --time="${ALIGN_TIME}" \
        --array="1-${N}%${SLURM_MAX_CONCURRENT}" \
        02_align.sh
}

submit_variant_call() {
    local dep_flag="${1:-}"
    sbatch ${dep_flag} \
        --account="${SLURM_ACCOUNT}" \
        --partition="${SLURM_PARTITION}" \
        --cpus-per-task="${CLAIR3_CPUS}" \
        --mem="${CLAIR3_MEM}" \
        --time="${CLAIR3_TIME}" \
        --array="1-${N}%${SLURM_MAX_CONCURRENT}" \
        03_variant_call.sh
}

submit_merge() {
    local dep_flag="${1:-}"
    sbatch ${dep_flag} \
        --account="${SLURM_ACCOUNT}" \
        --partition="${SLURM_PARTITION}" \
        --cpus-per-task="${MERGE_CPUS}" \
        --mem="${MERGE_MEM}" \
        --time="${MERGE_TIME}" \
        04_merge_vcfs.sh
}

submit_build() {
    local dep_flag="${1:-}"
    sbatch ${dep_flag} \
        --account="${SLURM_ACCOUNT}" \
        --partition="${SLURM_PARTITION}" \
        --cpus-per-task="${BUILD_CPUS}" \
        --mem="${BUILD_MEM}" \
        --time="${BUILD_TIME}" \
        05_build_pangenome.sh
}

STEP="${1:-}"
case "${STEP}" in
    align)        submit_align ;;
    variant_call) submit_variant_call ;;
    merge_vcfs)   submit_merge ;;
    build)        submit_build ;;
    all)
        echo ">>> Submitting full pipeline with dependencies (${N} samples)..."
        J1=$(submit_align | awk '{print $NF}')
        echo "    align:        ${J1}"
        J2=$(submit_variant_call "--dependency=afterok:${J1}" | awk '{print $NF}')
        echo "    variant_call: ${J2} (after ${J1})"
        J3=$(submit_merge        "--dependency=afterok:${J2}" | awk '{print $NF}')
        echo "    merge_vcfs:   ${J3} (after ${J2})"
        J4=$(submit_build        "--dependency=afterok:${J3}" | awk '{print $NF}')
        echo "    build:        ${J4} (after ${J3})"
        ;;
    *)
        echo "Usage: bash submit.sh {align|variant_call|merge_vcfs|build|all}"
        exit 1
        ;;
esac
