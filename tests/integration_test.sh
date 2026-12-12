#!/bin/bash
# AI HUB Recovery — Integration Test
# Testa o ciclo completo: export → manifest → verify → restore

set -euo pipefail

TEST_DIR="/tmp/ai-hub-recovery-test-$$"
BACKUP_DIR="${TEST_DIR}/backups"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== AI HUB Recovery Integration Test ==="
echo "Test directory: ${TEST_DIR}"

# Criar estrutura
mkdir -p "${BACKUP_DIR}"
mkdir -p "${TEST_DIR}/repos"

# Criar repositórios de teste fictícios
for repo in "ai-hub-test1" "ai-hub-test2"; do
    repo_dir="${TEST_DIR}/repos/${repo}"
    mkdir -p "${repo_dir}"
    cd "${repo_dir}"
    git init -q
    git config user.email "test@ai-hub.local"
    git config user.name "AI HUB Test"
    echo "# ${repo}" > README.md
    echo "test content" > file.txt
    git add .
    git commit -q -m "Initial commit"
    git tag -a "v1.0.0" -m "Version 1.0.0"
    echo "Created test repo: ${repo}"
done

# Testar export (usando repos locais)
echo ""
echo "--- Testando export-git-bundles.sh ---"
cd "${SCRIPT_DIR}"
BACKUP_DIR="${BACKUP_DIR}" ./scripts/export-git-bundles.sh

# Verificar se bundles foram criados
bundle_count=$(find "${BACKUP_DIR}" -name "*.bundle" | wc -l)
echo "Bundles criados: ${bundle_count}"

if [ "${bundle_count}" -eq 0 ]; then
    echo "❌ Falha: nenhum bundle criado"
    exit 1
fi

# Testar generate-manifest
echo ""
echo "--- Testando generate-manifest.sh ---"
BACKUP_DIR="${BACKUP_DIR}" ./scripts/generate-manifest.sh

manifest_file=$(find "${BACKUP_DIR}" -name "manifest-*.json" | head -1)
if [ ! -f "${manifest_file}" ]; then
    echo "❌ Manifesto não gerado"
    exit 1
fi
echo "Manifesto: ${manifest_file}"

# Testar verify-integrity
echo ""
echo "--- Testando verify-integrity.sh ---"
./scripts/verify-integrity.sh "${manifest_file}"

# Testar restore
echo ""
echo "--- Testando restore-from-bundles.sh ---"
RESTORE_DIR="${TEST_DIR}/restore" ./scripts/restore-from-bundles.sh "${manifest_file}"

# Verificar restauração
restored_count=$(find "${TEST_DIR}/restore" -mindepth 1 -maxdepth 1 -type d | wc -l)
echo "Repositórios restaurados: ${restored_count}"

if [ "${restored_count}" -eq 0 ]; then
    echo "❌ Falha: nenhum repositório restaurado"
    exit 1
fi

# Validar conteúdo restaurado
for repo in "ai-hub-test1" "ai-hub-test2"; do
    if [ -f "${TEST_DIR}/restore/${repo}/README.md" ]; then
        echo "✅ ${repo} restaurado corretamente"
    else
        echo "❌ ${repo} não encontrado na restauração"
        exit 1
    fi
done

# Limpeza
echo ""
echo "--- Limpando arquivos de teste ---"
rm -rf "${TEST_DIR}"

echo ""
echo "=== Todos os testes passaram! ==="