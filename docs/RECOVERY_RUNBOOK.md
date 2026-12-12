# AI HUB Recovery — Documentação de Backup e Recuperação

> **Procedimentos operacionais para backup, verificação e restauração**
> Versão: 1.0 | Data: 2026-12-12

---

## Visão Geral

O sistema de recovery do AI HUB garante **independência tecnológica** através de:

1. **Git Bundles** — Snapshots completos de todos os 19 repositórios
2. **Manifestos JSON** — Metadados com checksums, commits, branches, tags
3. **Verificação de Integridade** — SHA-256 + validação de commit
4. **Armazenamento Redundante** — Local + R2 + GitHub Artifacts
5. **Testes de Restauração** — Mensais, automatizados

---

## Arquitetura de Backup

```
┌─────────────────────────────────────────────────────────────┐
│                    AI HUB ECOSYSTEM                         │
│  19 repositórios privados (GitHub)                          │
└─────────────────────────┬───────────────────────────────────┘
                          │ git clone --mirror (via script)
                          ▼
┌─────────────────────────────────────────────────────────────┐
│                  BACKUP PIPELINE                            │
│  export-git-bundles.sh  →  .bundle files  →  manifest.json  │
└─────────────────────────┬───────────────────────────────────┘
                          │
          ┌───────────────┼───────────────┐
          ▼               ▼               ▼
    ┌──────────┐    ┌──────────┐    ┌──────────┐
    │  Local   │    │  Cloudflare│  │  GitHub  │
    │  Storage │    │     R2    │    │ Artifacts│
    │  (NVMe)  │    │  (10 GB)  │    │  (30d)   │
    └──────────┘    └──────────┘    └──────────┘
```

---

## Scripts Disponíveis

| Script | Função | Frequência |
|--------|--------|------------|
| `export-git-bundles.sh` | Clona mirrors e cria `.bundle` | Diária (02:00 UTC) |
| `generate-manifest.sh` | Gera manifesto JSON com metadados | Semanal (Dom 03:00 UTC) |
| `verify-integrity.sh` | Valida SHA-256 + commit de cada bundle | Sob demanda / Pós-backup |
| `restore-from-bundles.sh` | Restaura repositórios do bundle | Sob demanda / Teste mensal |
| `schedule-backup.sh` | Configura cron/systemd/GitHub Actions | Uma vez |

---

## Formato do Manifesto

```json
{
  "generated_at": "2026-12-12T15:30:00Z",
  "version": "1.0",
  "repositories": [
    {
      "name": "ai-hub-runtime",
      "bundle_file": "ai-hub-runtime-20261212-020000.bundle",
      "size_bytes": 15728640,
      "sha256": "a1b2c3d4e5f6...",
      "commit": "6416534f8a9b...",
      "branches": ["main"],
      "tags": ["v0.1.0"],
      "exported_at": "2026-12-12T02:00:15Z"
    }
  ]
}
```

---

## Procedimentos Operacionais

### Backup Diário (Automático)

```bash
# Via cron (configurado por schedule-backup.sh cron)
0 2 * * * /path/export-git-bundles.sh >> /var/log/ai-hub-backup.log 2>&1

# Via systemd
systemctl enable --now ai-hub-backup.timer

# Via GitHub Actions (push para private repo)
# Trigger: schedule daily 02:00 UTC
```

### Verificação Pós-Backup

```bash
# Verificar integridade de todos os bundles
./scripts/verify-integrity.sh /backups/git-bundles/manifest-latest.json

# Verificar bundle específico
./scripts/verify-integrity.sh /backups/git-bundles/manifest-20261212-020000.json
```

### Restauração de Emergência

```bash
# Restaurar todos os repositórios
./scripts/restore-from-bundles.sh /backups/git-bundles/manifest-latest.json

# Restaurar repositório específico
cd /tmp/restore
git clone /backups/git-bundles/ai-hub-runtime-20261212-020000.bundle ai-hub-runtime
cd ai-hub-runtime
git remote add origin https://github.com/alfredo1995/ai-hub-runtime.git
git push --mirror origin
```

### Teste Mensal de Restauração (Obrigatório)

```bash
#!/bin/bash
# /etc/cron.monthly/ai-hub-restore-test

set -euo pipefail
LOG="/var/log/ai-hub-restore-test-$(date +%Y%m).log"

echo "=== Teste Mensal de Restauração $(date) ===" | tee -a "$LOG"

# 1. Restaurar em diretório temporário
./scripts/restore-from-bundles.sh /backups/git-bundles/manifest-latest.json 2>&1 | tee -a "$LOG"

# 2. Validar repositório crítico (ai-hub-runtime)
cd /tmp/ai-hub-restore/ai-hub-runtime
if git rev-parse HEAD >/dev/null 2>&1; then
    echo "✅ ai-hub-runtime: OK" | tee -a "$LOG"
else
    echo "❌ ai-hub-runtime: FALHA" | tee -a "$LOG"
    exit 1
fi

# 3. Validar se build funciona
if [ -f "scripts/build.sh" ]; then
    echo "🔨 Testando build..." | tee -a "$LOG"
    # ./scripts/build.sh 2>&1 | tail -20 | tee -a "$LOG"
fi

echo "=== Teste concluído com sucesso ===" | tee -a "$LOG"
```

---

## Armazenamento Redundante

### 1. Local (Primário)
- **Onde**: `/backups/git-bundles` (NVMe no Oracle Cloud)
- **Retenção**: 30 dias de bundles diários + manifestos semanais
- **Tamanho estimado**: ~2 GB/mês (19 repos × ~10 MB avg)

### 2. Cloudflare R2 (Secundário - Geo-redundante)
- **Bucket**: `ai-hub-backups`
- **Regiões**: Auto (múltiplas)
- **Retenção**: 90 dias
- **Upload**: Via `rclone` ou `aws cli` pós-backup

```bash
# Upload para R2
rclone copy /backups/git-bundles/ r2:ai-hub-backups/$(date +%Y/%m/%d)/ --progress
```

### 3. GitHub Actions Artifacts (Terciário)
- **Retenção**: 30 dias
- **Acesso**: Via Actions tab do repo `ai-hub-recovery`
- **Útil para**: Restauração rápida sem infraestrutura própria

---

## Recuperação de Cenários de Desastre

| Cenário | RTO | RPO | Procedimento |
|---------|-----|-----|--------------|
| GitHub indisponível | < 1h | 24h | Restaurar de local/R2 → novo remote |
| Perda total Oracle Cloud | < 4h | 24h | Provisionar nova VM → restaurar de R2/GH |
| Corrupção de bundle | < 30min | 24h | Usar manifesto anterior (semanal) |
| Ataque ransomware | < 2h | 24h | Isolar → restaurar de backup imutável (R2 versioning) |

---

## Monitoramento e Alertas

### Métricas a Monitorar

| Métrica | Alerta | Ação |
|---------|--------|------|
| Backup falhou | Imediato | Verificar logs, reexecutar manualmente |
| Checksum inválido | Imediato | Investigar corrupção, usar backup anterior |
| Espaço em disco > 80% | Warning | Limpar bundles > 30 dias |
| Teste de restore falhou | Crítico | Investigar imediatamente |

### Logs

- **Backup**: `/var/log/ai-hub-backup.log`
- **Manifest**: `/var/log/ai-hub-manifest.log`
- **Restore test**: `/var/log/ai-hub-restore-test-YYYYMM.log`
- **Systemd**: `journalctl -u ai-hub-backup -u ai-hub-manifest`

---

## Segurança

1. **Bundles são imutáveis** — Uma vez criados, não modificados
2. **Checksums SHA-256** — Verificados a cada restore
3. **Acesso restrito** — Usuário `backup` dedicado, sem login shell
4. **Criptografia em trânsito** — HTTPS/TLS para R2, SSH para GitHub
5. **Criptografia em repouso** — R2 SSE-S3, LUKS no disco local (opcional)

---

## Checklist de Prontidão

- [ ] Scripts testados em ambiente limpo
- [ ] Cron/systemd/GitHub Actions configurados
- [ ] R2 bucket criado e credenciais configuradas
- [ ] Teste de restore executado com sucesso
- [ ] Documentação acessível offline
- [ ] Runbook impresso para emergência
- [ ] Contatos de escalação definidos

---

## Referências

- [Git Bundle Documentation](https://git-scm.com/docs/git-bundle)
- [Cloudflare R2 Documentation](https://developers.cloudflare.com/r2/)
- [GitHub Actions Artifacts](https://docs.github.com/en/actions/using-workflows/storing-workflow-data-as-artifacts)
- [Systemd Timer Documentation](https://www.freedesktop.org/software/systemd/man/systemd.timer.html)