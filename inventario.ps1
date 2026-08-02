# =========================================================================
# SCRIPT DE INVENTARIO CENTRALIZADO - HARDWARE + SOFTWARE
# Roda em cada maquina via GPO (pre-logon) e grava um CSV individual
# numa pasta de rede compartilhada.
# =========================================================================

# ---------------------------------------------------------------------
# CONFIGURACAO: valor padrao (fictício) - so usado se nao existir config.local.ps1
# ---------------------------------------------------------------------
$ServidorInventario = "\\SEU-SERVIDOR\compart\Script\inventario"

# Se existir um config.local.ps1 na mesma pasta (nao versionado, ver .gitignore),
# ele sobrescreve $ServidorInventario com o caminho real do seu ambiente.
$configLocal = Join-Path $PSScriptRoot "config.local.ps1"
if (Test-Path $configLocal) { . $configLocal }

$pastaRede  = $ServidorInventario
$pastaDados = "$pastaRede\dados"

if (-not (Test-Path $pastaDados)) {
    New-Item -ItemType Directory -Path $pastaDados -Force -ErrorAction SilentlyContinue | Out-Null
}
if (-not (Test-Path $pastaRede)) { exit }

# 1. IDENTIFICACAO BASICA E USUARIO
$hostname = $env:COMPUTERNAME
$ultimoUsuario = "Nao identificado"
$dataModificacao = "N/A"
$perfisIgnorar = @("Public", "Publico", "Default", "All Users", "Default User", "administrator", "administrador")

try {
    $ultimoPerfil = Get-ChildItem -Path "C:\Users" -Directory |
                    Where-Object { $perfisIgnorar -notcontains $_.Name } |
                    Sort-Object LastWriteTime -Descending |
                    Select-Object -First 1
    if ($ultimoPerfil) {
        $ultimoUsuario = $ultimoPerfil.Name
        $dataModificacao = $ultimoPerfil.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
    }
} catch { $ultimoUsuario = "Erro ao ler perfis" }

# 2. COLETA DE SYSTEMINFO (Via WMI/CIM - Sem erros de codificacao)
try {
    $osInfo = Get-CimInstance -ClassName Win32_OperatingSystem
    $computerInfo = Get-CimInstance -ClassName Win32_ComputerSystem
    $biosInfo = Get-CimInstance -ClassName Win32_Bios
    $processorInfo = Get-CimInstance -ClassName Win32_Processor | Select-Object -First 1

    $soNome = $osInfo.Caption
    $soVersao = "$($osInfo.Version) compilacao $($osInfo.BuildNumber)"
    $soInstalacao = $osInfo.InstallDate.ToString("dd/MM/yyyy, HH:mm:ss")
    $modeloMesa = $computerInfo.Model
    $processador = $processorInfo.Name
    $biosVersao = "$($biosInfo.Manufacturer) $($biosInfo.SMBIOSBIOSVersion), $($biosInfo.ReleaseDate.ToString('dd/MM/yyyy'))"

    # Conversao de Bytes para MB
    $memoriaTotal = "[{0:N0} MB]" -f ($osInfo.TotalVisibleMemorySize / 1024)
    $memoriaDisponivel = "[{0:N0} MB]" -f ($osInfo.FreePhysicalMemory / 1024)
} catch {
    $soNome = $soVersao = $soInstalacao = $modeloMesa = $processador = $biosVersao = $memoriaTotal = $memoriaDisponivel = "Erro na coleta"
}

# 2.1. MAC ADDRESS (Adaptador fisico conectado; fallback para qualquer adaptador com IP habilitado)
$macAddress = "Nao identificado"
try {
    $adaptadorFisico = Get-CimInstance -ClassName Win32_NetworkAdapter -Filter "PhysicalAdapter = True AND NetConnectionStatus = 2" |
                        Where-Object { $_.MACAddress } |
                        Select-Object -First 1

    if ($adaptadorFisico) {
        $macAddress = $adaptadorFisico.MACAddress
    } else {
        $adaptadorFallback = Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter "IPEnabled = True" |
                              Where-Object { $_.MACAddress } |
                              Select-Object -First 1
        if ($adaptadorFallback) {
            $macAddress = $adaptadorFallback.MACAddress
        }
    }
} catch {
    $macAddress = "Erro ao ler MAC"
}

# 3. PROGRAMAS INSTALADOS (Leitura do Registro)
$caminhosRegistry = @(
    "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)
$programasBrutos = Get-ItemProperty $caminhosRegistry -ErrorAction SilentlyContinue |
                   Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 }

# ---------------------------------------------------------------------
# 4. VERIFICACAO DETALHADA DE SOFTWARES OBRIGATORIOS
#
# Kaspersky, TeamViewer e Google Chrome sao mantidos como exemplos reais
# porque sao produtos comerciais genericos (nao identificam a empresa).
#
# "NexusERP" abaixo e um EXEMPLO FICTICIO no lugar do sistema de gestao
# interno especifico da empresa original - troque pelo nome do software
# de gestao/ERP que sua organizacao realmente usa.
# ---------------------------------------------------------------------
$temKaspersky   = "NAO INSTALADO"
$temTeamViewer  = "NAO INSTALADO"
$temChrome      = "NAO INSTALADO"
$temNexusERP    = "NAO INSTALADO"   # Ex: sistema de gestao interno (nome fictício)
$versaoOffice   = "NAO INSTALADO"
$outrosProgramas = [System.Collections.Generic.List[string]]::new()

foreach ($prog in $programasBrutos) {
    $nome = $prog.DisplayName.Trim()
    $versao = if ($prog.DisplayVersion) { $prog.DisplayVersion.Trim() } else { "Desconhecida" }

    if ($nome -like "*Kaspersky*") {
        $temKaspersky = "INSTALADO ($versao)"
    }
    elseif ($nome -like "*TeamViewer*") {
        $temTeamViewer = "INSTALADO ($versao)"
    }
    elseif ($nome -like "*Google Chrome*") {
        $temChrome = "INSTALADO ($versao)"
    }
    elseif ($nome -like "*NexusERP*" -or $nome -like "*Nexus ERP*") {
        $temNexusERP = "INSTALADO ($versao)"
    }
    # Filtro do Office: ignora explicitamente Add-ins, Proofing tools, ODT e foca no app principal/suite
    elseif (
        ($nome -like "*Microsoft*Office*" -or $nome -like "*Microsoft 365*") -and
        $nome -notlike "*Language*" -and
        $nome -notlike "*Proof*" -and
        $nome -notlike "*Add-in*" -and
        $nome -notlike "*C2R*" -and
        $nome -notlike "*Deployment Kit*"
    ) {
        $versaoOffice = "$nome ($versao)"
    }
    else {
        $outrosProgramas.Add("$nome ($versao)")
    }
}

# SE O FILTRO POR SUITE FALHAR: Tenta validar se existe o Word ou Excel isolados para preencher a coluna
if ($versaoOffice -eq "NAO INSTALADO") {
    $wordOrExcel = $programasBrutos | Where-Object { $_.DisplayName -like "*Microsoft Word*" -or $_.DisplayName -like "*Microsoft Excel*" } | Select-Object -First 1
    if ($wordOrExcel) {
        $versaoOffice = "$($wordOrExcel.DisplayName.Trim()) ($($wordOrExcel.DisplayVersion.Trim()))"
    }
}

$listaOutrosProgramas = $outrosProgramas -join " | "

# 5. MONTAGEM EXATA DA ORDEM DAS COLUNAS SOLICITADAS
$dadosMaquina = [PSCustomObject][ordered]@{
    'DATA DO INVENTARIO'     = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    'HOSTNAME'               = $hostname
    'MAC ADDRESS'            = $macAddress
    'LAST USER'              = $ultimoUsuario
    'SISTEMA OPERACIONAL'    = $soNome
    'MEMORIA FISICA'         = $memoriaTotal

    # Bloco de Programas Obrigatorios (ajuste conforme sua politica)
    'OFFICE'                 = $versaoOffice
    'GOOGLE CHROME'          = $temChrome
    'NEXUS_ERP'              = $temNexusERP
    'KASPERSKY'              = $temKaspersky
    'TEAMVIEWER'             = $temTeamViewer

    # Detalhes de hardware e sistema no fim do arquivo
    'VERSAO_SO'              = $soVersao
    'DATA_INSTALACAO_SO'     = $soInstalacao
    'MODELO_SISTEMA'         = $modeloMesa
    'PROCESSADOR'            = $processador
    'VERSAO_BIOS'            = $biosVersao
    'MEMORIA_DISPONIVEL'     = $memoriaDisponivel
    'DATA_MODIFICACAO_USER'  = $dataModificacao
    'DEMAIS_PROGRAMAS'       = $listaOutrosProgramas
}

# 6. SALVAMENTO DIRETO
$arquivoDestino = "$pastaDados\$hostname.csv"
$dadosMaquina | Export-Csv -Path $arquivoDestino -NoTypeInformation -Encoding UTF8 -Delimiter ";"
