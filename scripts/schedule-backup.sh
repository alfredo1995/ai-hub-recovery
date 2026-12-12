#!/bin/bash
# AI HUB Recovery — Schedule Backups
# Configura agendamento automático de backups via cron/systemd

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXPORT_SCRIPT="${SCRIPT_DIR}/export-git-bundles.sh"
GENERATE_MANIFEST="${SCRIPT_DIR}/generate-manifest.sh"

# Verificar scripts
for script in "${EXPORT_SCRIPT}" "${GENERATE_MANIFEST}"; do
    if [ ! -f "${script}" ]; then
        echo "❌ Script não encontrado: ${script}"
        exit 1
    fi
    chmod +x "${script}"
done

echo "=== AI HUB Backup Scheduler ==="
echo ""

# Opção 1: Cron
setup_cron() {
    echo "Configurando cron job..."
    
    # Daily git bundles at 02:00 UTC
    (crontab -l 2>/dev/null | grep -v "ai-hub-backup"; echo "0 2 * * * ${EXPORT_SCRIPT} >> /var/log/ai-hub-backup.log 2>&1") | crontab -
    
    # Weekly manifest regeneration on Sundays at 03:00 UTC
    (crontab -l 2>/dev/null | grep -v "ai-hub-manifest"; echo "0 3 * * 0 ${GENERATE_MANIFEST} >> /var/log/ai-hub-manifest.log 2>&1") | crontab -
    
    echo "✅ Cron jobs configurados:"
    crontab -l | grep ai-hub
}

# Opção 2: Systemd timers (mais robusto)
setup_systemd() {
    echo "Configurando systemd timers..."
    
    # Service para export
    cat > /etc/systemd/system/ai-hub-backup.service << EOF
[Unit]
Description=AI HUB Git Bundle Export
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=${EXPORT_SCRIPT}
Environment=BACKUP_DIR=/backups/git-bundles
User=backup
Group=backup
StandardOutput=journal
StandardError=journal
EOF

    # Timer diário
    cat > /etc/systemd/system/ai-hub-backup.timer << EOF
[Unit]
Description=Daily AI HUB Backup

[Timer]
OnCalendar=daily
Persistent=true
RandomizedDelaySec=30m

[Install]
WantedBy=timers.target
EOF

    # Service para manifesto semanal
    cat > /etc/systemd/system/ai-hub-manifest.service << EOF
[Unit]
Description=AI HUB Manifest Generation
After=network-online.target

[Service]
Type=oneshot
ExecStart=${GENERATE_MANIFEST}
Environment=BACKUP_DIR=/backups/git-bundles
User=backup
Group=backup
StandardOutput=journal
StandardError=journal
EOF

    cat > /etc/systemd/system/ai-hub-manifest.timer << EOF
[Unit]
Description=Weekly AI HUB Manifest

[Timer]
OnCalendar=weekly
Persistent=true
RandomizedDelaySec=1h

[Install]
WantedBy=timers.target
EOF

    systemctl daemon-reload
    systemctl enable --now ai-hub-backup.timer ai-hub-manifest.timer
    
    echo "✅ Systemd timers configurados e ativados"
    systemctl list-timers | grep ai-hub
}

# Opção 3: GitHub Actions (para repositórios)
setup_github_actions() {
    echo "Gerando workflow GitHub Actions..."
    
    mkdir -p .github/workflows
    
    cat > .github/workflows/backup.yml << EOF
name: AI HUB Scheduled Backup

on:
  schedule:
    - cron: '0 2 * * *'  # Daily at 02:00 UTC
    - cron: '0 3 * * 0'  # Weekly manifest on Sundays
  workflow_dispatch:  # Manual trigger

permissions:
  contents: read

jobs:
  backup:
    name: Export Git Bundles
    runs-on: ubuntu-latest
    if: github.event_name == 'schedule' && github.event.schedule == '0 2 * * *' || github.event_name == 'workflow_dispatch'
    steps:
      - name: Checkout recovery repo
        uses: actions/checkout@v4
        with:
          repository: alfredo1995/ai-hub-recovery
          token: \${{ secrets.GITHUB_TOKEN }}
      
      - name: Setup SSH for private repos
        uses: webfactory/ssh-agent@v0.8
        with:
          ssh-private-key: \${{ secrets.BACKUP_SSH_KEY }}
      
      - name: Export bundles
        run: |
          chmod +x scripts/export-git-bundles.sh
          BACKUP_DIR=/tmp/backups ./scripts/export-git-bundles.sh
      
      - name: Upload bundles as artifacts
        uses: actions/upload-artifact@v4
        with:
          name: git-bundles-\${{ github.run_id }}
          path: /tmp/backups/*.bundle
          retention-days: 30

  manifest:
    name: Generate Manifest
    runs-on: ubuntu-latest
    if: github.event_name == 'schedule' && github.event.schedule == '0 3 * * 0' || github.event_name == 'workflow_dispatch'
    needs: backup
    steps:
      - name: Download bundles
        uses: actions/download-artifact@v4
        with:
          name: git-bundles-\${{ needs.backup.outputs.run_id }}
          path: /tmp/backups
      
      - name: Generate manifest
        run: |
          chmod +x scripts/generate-manifest.sh
          BACKUP_DIR=/tmp/backups ./scripts/generate-manifest.sh
      
      - name: Commit manifest
        run: |
          git config user.name "ai-hub-bot"
          git config user.email "ai-hub-bot@users.noreply.github.com"
          cp /tmp/backups/manifest-*.json manifest-latest.json
          git add manifest-latest.json
          git commit -m "chore: update backup manifest [skip ci]" || echo "No changes"
          git push
        env:
          GITHUB_TOKEN: \${{ secrets.GITHUB_TOKEN }}
EOF

    echo "✅ Workflow GitHub Actions gerado em .github/workflows/backup.yml"
}

# Menu principal
case "${1:-menu}" in
    cron)
        setup_cron
        ;;
    systemd)
        setup_systemd
        ;;
    github)
        setup_github_actions
        ;;
    all)
        setup_cron
        setup_systemd
        setup_github_actions
        ;;
    *)
        echo "Uso: $0 {cron|systemd|github|all}"
        echo ""
        echo "  cron      - Configura cron jobs locais"
        echo "  systemd   - Configura systemd timers (requer root)"
        echo "  github    - Gera workflow GitHub Actions"
        echo "  all       - Todas as opções acima"
        ;;
esac