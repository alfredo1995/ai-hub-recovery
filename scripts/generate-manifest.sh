#!/bin/bash
# AI HUB Recovery — Generate Manifest
# Gera manifesto de backup a partir de bundles existentes

set -euo pipefail

BACKUP_DIR="${BACKUP_DIR:-/backups/git-bundles}"
OUTPUT_FILE="${OUTPUT_FILE:-${BACKUP_DIR}/manifest-$(date -u +%Y%m%d-%H%M%S).json}"

echo "=== Gerando Manifesto ==="
echo "Diretório: ${BACKUP_DIR}"
echo "Saída: ${OUTPUT_FILE}"

# Iniciar JSON
cat > "${OUTPUT_FILE}" << EOF
{
  "generated_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "version": "1.0",
  "repositories": []
}
EOF

bundles=$(find "${BACKUP_DIR}" -name "*.bundle" -type f | sort)

if [ -z "${bundles}" ]; then
    echo "Nenhum bundle encontrado em ${BACKUP_DIR}"
    exit 1
fi

echo "${bundles}" | while IFS= read -r bundle_path; do
    bundle_file=$(basename "${bundle_path}")
    # Extrair nome do repo do filename (repo-YYYYMMDD-HHMMSS.bundle)
    repo_name=$(echo "${bundle_file}" | sed -E 's/^(.+)-[0-9]{8}-[0-9]{6}\.bundle$/\1/')
    
    echo "Processando ${repo_name}..."
    
    # Verificar se bundle é válido
    temp_dir="/tmp/manifest-${repo_name}-$$"
    if git clone "${bundle_path}" "${temp_dir}" >/dev/null 2>&1; then
        cd "${temp_dir}"
        
        size=$(stat -c%s "${bundle_path}" 2>/dev/null || stat -f%z "${bundle_path}")
        sha256=$(sha256sum "${bundle_path}" | cut -d' ' -f1)
        commit=$(git rev-parse HEAD)
        branches=$(git branch -r | sed 's/origin\///' | jq -R . | jq -s .)
        tags=$(git tag | jq -R . | jq -s .)
        
        manifest_entry=$(cat << META
    {
      "name": "${repo_name}",
      "bundle_file": "${bundle_file}",
      "size_bytes": ${size},
      "sha256": "${sha256}",
      "commit": "${commit}",
      "branches": ${branches},
      "tags": ${tags},
      "exported_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    }
META
)
        
        jq --argjson entry "${manifest_entry}" '.repositories += [$entry]' "${OUTPUT_FILE}" > "${OUTPUT_FILE}.tmp" && mv "${OUTPUT_FILE}.tmp" "${OUTPUT_FILE}"
        
        echo "  ✅ ${repo_name} (${size} bytes, commit: ${commit:0:8})"
        
        cd - > /dev/null
        rm -rf "${temp_dir}"
    else
        echo "  ❌ ${repo_name} - bundle inválido"
        rm -rf "${temp_dir}" 2>/dev/null || true
    fi
done

echo ""
echo "Manifesto gerado: ${OUTPUT_FILE}"
cat "${OUTPUT_FILE}" | jq .

# Criar symlink para latest
ln -sf "$(basename "${OUTPUT_FILE}")" "${BACKUP_DIR}/manifest-latest.json"
echo "Symlink manifest-latest.json atualizado"