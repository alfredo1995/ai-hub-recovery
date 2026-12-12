#!/bin/bash
# AI HUB Recovery — Export Git Bundles
# Gera bundles Git de todos os repositórios para backup offline

set -euo pipefail

# Configuração
REPOS=(
    "ai-hub"
    "ai-hub-core"
    "ai-hub-runtime"
    "ai-hub-models"
    "ai-hub-vendor"
    "ai-hub-tools"
    "ai-hub-extensions"
    "ai-hub-sdk"
    "ai-hub-infrastructure"
    "ai-hub-recovery"
    "ai-hub-packages"
    "ai-hub-survival-tests"
    "ai-hub-mirror-llama-cpp"
    "ai-hub-mirror-ggml"
    "ai-hub-mirror-candle"
    "ai-hub-mirror-tokenizers"
    "ai-hub-mirror-onnxruntime"
    "ai-hub-mirror-mlc-llm"
    "ai-hub-mirror-wasmedge"
)

OWNER="alfredo1995"
BACKUP_DIR="${BACKUP_DIR:-/backups/git-bundles}"
DATE=$(date -u +%Y%m%d-%H%M%S)
MANIFEST_FILE="${BACKUP_DIR}/manifest-${DATE}.json"

# Criar diretório de backup
mkdir -p "${BACKUP_DIR}"

echo "=== AI HUB Git Bundle Export ==="
echo "Data: $(date -u)"
echo "Diretório: ${BACKUP_DIR}"
echo "Repositórios: ${#REPOS[@]}"
echo ""

# Iniciar manifesto JSON
cat > "${MANIFEST_FILE}" << EOF
{
  "generated_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "version": "1.0",
  "repositories": []
}
EOF

export_bundle() {
    local repo=$1
    local bundle_file="${BACKUP_DIR}/${repo}-${DATE}.bundle"
    local temp_dir="/tmp/${repo}-export"
    
    echo "Exportando ${repo}..."
    
    # Clonar mirror (mais rápido que original)
    rm -rf "${temp_dir}"
    if git clone --mirror "https://github.com/${OWNER}/${repo}.git" "${temp_dir}" 2>/dev/null; then
        cd "${temp_dir}"
        
        # Criar bundle com todas as refs
        if git bundle create "${bundle_file}" --all; then
            local size=$(stat -c%s "${bundle_file}" 2>/dev/null || stat -f%z "${bundle_file}")
            local sha256=$(sha256sum "${bundle_file}" | cut -d' ' -f1)
            local commit=$(git rev-parse HEAD)
            
            echo "  ✅ Bundle criado: $(basename "${bundle_file}") (${size} bytes, SHA256: ${sha256:0:16}...)"
            
            # Atualizar manifesto
            local manifest_entry=$(cat << META
    {
      "name": "${repo}",
      "bundle_file": "$(basename "${bundle_file}")",
      "size_bytes": ${size},
      "sha256": "${sha256}",
      "commit": "${commit}",
      "branches": $(git branch -r | sed 's/origin\///' | jq -R . | jq -s .),
      "tags": $(git tag | jq -R . | jq -s .),
      "exported_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    }
META
)
            # Usar jq para atualizar o JSON corretamente
            jq --argjson entry "${manifest_entry}" '.repositories += [$entry]' "${MANIFEST_FILE}" > "${MANIFEST_FILE}.tmp" && mv "${MANIFEST_FILE}.tmp" "${MANIFEST_FILE}"
            
            cd - > /dev/null
            return 0
        else
            echo "  ❌ Falha ao criar bundle para ${repo}"
            cd - > /dev/null
            return 1
        fi
    else
        echo "  ❌ Falha ao clonar ${repo}"
        return 1
    fi
}

# Exportar todos os repositórios
success=0
failed=0

for repo in "${REPOS[@]}"; do
    if export_bundle "${repo}"; then
        ((success++))
    else
        ((failed++))
    fi
done

echo ""
echo "=== Resumo ==="
echo "Sucesso: ${success}"
echo "Falhas: ${failed}"
echo "Manifesto: ${MANIFEST_FILE}"

# Verificar manifesto final
echo ""
echo "Manifesto final:"
cat "${MANIFEST_FILE}" | jq .

exit $([ ${failed} -eq 0 ] && echo 0 || echo 1)