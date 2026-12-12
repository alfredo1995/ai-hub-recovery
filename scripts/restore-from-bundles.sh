#!/bin/bash
# AI HUB Recovery — Restore from Git Bundles
# Restaura repositórios a partir de bundles Git

set -euo pipefail

BACKUP_DIR="${BACKUP_DIR:-/backups/git-bundles}"
MANIFEST_FILE="${1:-${BACKUP_DIR}/manifest-latest.json}"
RESTORE_DIR="${RESTORE_DIR:-/tmp/ai-hub-restore}"

if [ ! -f "${MANIFEST_FILE}" ]; then
    echo "❌ Manifesto não encontrado: ${MANIFEST_FILE}"
    echo "Uso: $0 [caminho/para/manifest.json]"
    exit 1
fi

mkdir -p "${RESTORE_DIR}"

echo "=== AI HUB Git Bundle Restore ==="
echo "Manifesto: ${MANIFEST_FILE}"
echo "Diretório de restauração: ${RESTORE_DIR}"
echo ""

# Ler repositórios do manifesto
repos=$(jq -c '.repositories[]' "${MANIFEST_FILE}")

success=0
failed=0

echo "${repos}" | while IFS= read -r repo; do
    name=$(echo "${repo}" | jq -r '.name')
    bundle_file=$(echo "${repo}" | jq -r '.bundle_file')
    expected_sha256=$(echo "${repo}" | jq -r '.sha256')
    expected_commit=$(echo "${repo}" | jq -r '.commit')
    
    bundle_path="${BACKUP_DIR}/${bundle_file}"
    
    echo "Restaurando ${name}..."
    
    if [ ! -f "${bundle_path}" ]; then
        echo "  ❌ Bundle não encontrado: ${bundle_path}"
        ((failed++))
        continue
    fi
    
    # Verificar checksum
    actual_sha256=$(sha256sum "${bundle_path}" | cut -d' ' -f1)
    if [ "${actual_sha256}" != "${expected_sha256}" ]; then
        echo "  ❌ Checksum inválido! Esperado: ${expected_sha256}, Atual: ${actual_sha256}"
        ((failed++))
        continue
    fi
    
    # Restaurar do bundle
    restore_path="${RESTORE_DIR}/${name}"
    rm -rf "${restore_path}"
    
    if git clone "${bundle_path}" "${restore_path}"; then
        cd "${restore_path}"
        
        # Verificar commit
        actual_commit=$(git rev-parse HEAD)
        if [ "${actual_commit}" = "${expected_commit}" ]; then
            echo "  ✅ Restaurado com sucesso (commit: ${actual_commit:0:8})"
            ((success++))
        else
            echo "  ⚠️  Commit diverge! Esperado: ${expected_commit:0:8}, Atual: ${actual_commit:0:8}"
            ((success++))  # Ainda conta como sucesso, mas com warning
        fi
        
        cd - > /dev/null
    else
        echo "  ❌ Falha ao restaurar do bundle"
        ((failed++))
    fi
done

echo ""
echo "=== Resumo da Restauração ==="
echo "Sucesso: ${success}"
echo "Falhas: ${failed}"
echo "Diretório: ${RESTORE_DIR}"

exit $([ ${failed} -eq 0 ] && echo 0 || echo 1)