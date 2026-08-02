# =========================================================================
# SCRIPT CONSOLIDADOR DE INVENTARIO (RODA NA REDE, VIA TAREFA AGENDADA/ADMIN)
# =========================================================================

# ---------------------------------------------------------------------
# CONFIGURACAO: valor padrao (fictício) - so usado se nao existir config.local.ps1
# ---------------------------------------------------------------------
$ServidorInventario = "\\SEU-SERVIDOR\compart\Script\inventario"

# Se existir um config.local.ps1 na mesma pasta (nao versionado, ver .gitignore),
# ele sobrescreve $ServidorInventario com o caminho real do seu ambiente.
$configLocal = Join-Path $PSScriptRoot "config.local.ps1"
if (Test-Path $configLocal) { . $configLocal }

$pastaRede      = $ServidorInventario
$pastaDados     = "$pastaRede\dados"
$relatorioFinal = "$pastaRede\consolidado.csv"

Write-Host "[+] Lendo arquivos individuais das maquinas..." -ForegroundColor Cyan

if (Test-Path $pastaDados) {
    $arquivosMaquinas = Get-ChildItem -Path $pastaDados -Filter "*.csv"

    if ($arquivosMaquinas.Count -gt 0) {
        Write-Host "[+] Unificando $($arquivosMaquinas.Count) maquinas no relatorio..." -ForegroundColor Yellow

        # Junta todos os arquivos de uma vez so na memoria
        $dadosUnificados = foreach ($arquivo in $arquivosMaquinas) {
            Import-Csv -Path $arquivo.FullName -Delimiter ";" -Encoding UTF8
        }

        # REMOVE DUPLICIDADE: Garante que se houver registros repetidos,
        # o relatorio final guardara apenas a versao com a data de inventario mais recente.
        $dadosFiltrados = $dadosUnificados |
                          Sort-Object 'DATA DO INVENTARIO' -Descending |
                          Group-Object HOSTNAME |
                          ForEach-Object { $_.Group | Select-Object -First 1 }

        # Exporta para a planilha final
        $dadosFiltrados | Export-Csv -Path $relatorioFinal -NoTypeInformation -Encoding UTF8 -Delimiter ";"

        Write-Host "[SUCCESS] Relatorio unificado atualizado com sucesso em: $relatorioFinal" -ForegroundColor Green
    } else {
        Write-Host "[ERROR] Nenhum arquivo individual encontrado em $pastaDados" -ForegroundColor Red
    }
} else {
    Write-Host "[ERROR] Pasta de dados nao acessivel." -ForegroundColor Red
}
