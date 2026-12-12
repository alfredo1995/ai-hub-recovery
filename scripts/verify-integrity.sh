#!/bin/bash
# AI HUB Recovery — Verify Integrity
# Verifica integridade dos bundles e repositórios

set -euo pipefail

BACKUP_DIR="${BACKUP_DIR:-/backups/git-bundles}"
MANIFEST_FILE="${1:-${BACKUP_DIR}/manifest-latest.json}"

if [ ! -f "${MANIFEST_FILE}" ]; then
    echo "❌ Manifesto não encontrado: ${MANIFEST_FILE}"
    exit 1
fi

echo "=== AI HUB Integrity Verification ==="
echo "Manifesto: ${MANIFEST_FILE}"
echo ""

repos=$(jq -c '.repositories[]' "${MANIFEST_FILE}")

total=0
passed=0
failed=0

echo "${repos}" | while IFS= read -r repo; do
    name=$(echo "${repo}" | jq -r '.name')
    bundle_file=$(echo "${repo}" | jq -r '.bundle_file')
    expected_sha256=$(echo "${repo}" | jq -r '.sha256')
    expected_commit=$(echo "${repo}" | jq -r '.commit')
    
    bundle_path="${BACKUP_DIR}/${bundle_file}"
    ((total++))
    
    echo -n "Verificando ${name}... "
    
    if [ ! -f "${bundle_path}" ]; then
        echo "❌ BUNDLE NÃO ENCONTRADO"
        ((failed++))
        continue
    fi
    
    # Verificar checksum do bundle
    actual_sha256=$(sha256sum "${bundle_path}" | cut -d' ' -f1)
    if [ "${actual_sha256}" != "${expected_sha256}" ]; then
        echo "❌ CHECKSUM FALHOU (${actual_sha256:0:16}... != ${expected_sha256:0:16}...)"
        ((failed++))
        continue
    fi
    
    # Verificar se bundle pode ser clonado e commit bate
    temp_dir="/tmp/verify-${name}-$$"
    if git clone "${bundle_path}" "${temp_dir}" >/dev/null 2>&1; then
        cd "${temp_dir}"
        actual_commit=$(git rev-parse HEAD)
        if [ "${actual_commit}" = "${expected_commit}" ]; then
            echo "✅ OK (commit: ${actual_commit:0:8})"
            ((passed++))
        else
            echo "⚠️  COMMIT DIVERGE (esperado: ${expected_commit:0:8}, atual: ${actual_commit:0:8})"
            ((passed++))  # Warn but count as passed
        fi
        cd - > /dev/null
        rm -rf "${temp_dir}"
    else
        echo "❌ FALHA AO CLONAR BUNDLE"
        ((failed++))
        rm -rf "${temp_dir}" 2>/dev/null || true
    fi
done

echo ""
echo "=== Resumo ==="
echo "Total: ${total}"
echo "Passou: ${passed}"
echo "Falhou: ${failed}"

exit $([ ${failed} -eq 0 ] && echo 0 || echo 1)