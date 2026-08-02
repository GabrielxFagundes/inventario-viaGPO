# Inventário de Máquinas via GPO

Sistema simples de inventário de hardware e software para ambientes Windows/Active Directory, disparado via **Política de Grupo (GPO)** no pré-logon, sem precisar de agente instalado em cada máquina.

> Este repositório é uma versão **sanitizada** de um script interno: nomes de servidor, IPs e o nome do software de gestão interna original foram substituídos por placeholders/exemplos fictícios. Veja a seção [Configuração](#configuração) antes de usar.

## Como funciona

```
┌─────────────────┐      GPO (pré-logon)       ┌──────────────────────┐
│  Máquina do      │ ───────────────────────►  │  rodar_inventario.bat│
│  usuário         │                            └──────────┬───────────┘
└─────────────────┘                                        │ dispara
                                                             ▼
                                                   ┌──────────────────┐
                                                   │  inventario.ps1  │
                                                   │  coleta HW/SW    │
                                                   └────────┬─────────┘
                                                             │ grava
                                                             ▼
                                          \\servidor\compart\...\dados\HOSTNAME.csv
                                                             │
                                                             │ (agendado, ex: 1x/dia)
                                                             ▼
                                                   ┌──────────────────┐
                                                   │ consolidar.ps1   │
                                                   │ une tudo em 1 CSV│
                                                   └────────┬─────────┘
                                                             │
                                                             ▼
                                              consolidado.csv (chave: HOSTNAME + MAC)
                                                             │
                                                             ▼
                                                  Import para banco de dados
```

1. **`rodar_inventario.bat`** é disparado pela GPO como *script de pré-logon* (roda com o contexto de sistema, antes do usuário logar, então tem permissão de ler o registro completo da máquina).
2. Ele chama **`inventario.ps1`**, que roda localmente na máquina do usuário e coleta:
   - Identificação: hostname, MAC address, último usuário logado.
   - Hardware: modelo, processador, BIOS, memória.
   - Sistema operacional: nome, versão, data de instalação.
   - Programas obrigatórios (lista configurável — ver abaixo).
   - Lista completa de programas instalados (coluna `DEMAIS_PROGRAMAS`).
3. Cada máquina grava o próprio CSV em uma pasta de rede compartilhada, em `dados\<HOSTNAME>.csv` — todos os usuários têm permissão de **escrita** nessa pasta (mas idealmente não de leitura/alteração dos arquivos de outras máquinas, se sua política de compartilhamento permitir restringir isso).
4. **`consolidar.ps1`** roda separadamente (ex: tarefa agendada num servidor, 1x por dia) e une todos os CSVs individuais em um único `consolidado.csv`, removendo duplicidade por `HOSTNAME` (mantém sempre o registro mais recente por `DATA DO INVENTARIO`).
5. O `consolidado.csv` é a fonte para importar num banco de dados, usando **MAC ADDRESS + HOSTNAME** como chaves para identificar e gerenciar os equipamentos ao longo do tempo (mesmo se o hostname mudar, ou a máquina for reformatada).

## Configuração

Os scripts vêm com um caminho de rede **fictício** (`\\SEU-SERVIDOR\compart\Script\inventario`) como padrão. Para não expor o IP/servidor real da sua rede num repositório público, use o mecanismo de config local:

1. Copie `scripts/config.local.ps1.example` → `scripts/config.local.ps1`
2. Copie `scripts/config.local.bat.example` → `scripts/config.local.bat`
3. Edite os dois com o caminho real do seu compartilhamento (ex: `\\10.x.x.x\compart\Script\inventario`)

Esses dois arquivos (`config.local.ps1` e `config.local.bat`) já estão no `.gitignore` — nunca serão commitados. `inventario.ps1` e `consolidar.ps1` carregam automaticamente o `config.local.ps1` se ele existir na mesma pasta; `rodar_inventario.bat` faz o mesmo com `config.local.bat`.

> Nota sobre o `.bat` disparado pela GPO: como ele *é* o ponto de entrada, a GPO em si vai apontar para o caminho de rede real (isso é inevitável — a GPO precisa saber onde buscar o script). O `config.local.bat` resolve o problema de **não deixar esse caminho commitado no repositório**, mas o `.bat` que efetivamente fica na pasta de rede/GPO da sua empresa terá o caminho real preenchido localmente, fora do controle de versão.

### Lista de programas obrigatórios

Em `inventario.ps1`, na seção **4. VERIFICAÇÃO DETALHADA DE SOFTWARES OBRIGATÓRIOS**, ajuste a lista para os softwares que sua política interna realmente exige. Por padrão o script já reconhece:

- Kaspersky (antivírus)
- TeamViewer (acesso remoto)
- Google Chrome (navegador)
- Microsoft Office / Microsoft 365
- `NexusERP` — **placeholder fictício** no lugar do sistema de gestão específico da empresa original. Troque `"*NexusERP*"` pelo nome do seu ERP/sistema de gestão real.

Qualquer outro programa instalado que não caia nessas categorias é listado em `DEMAIS_PROGRAMAS`.

## Estrutura do repositório

```
inventario-gpo/
├── scripts/
│   ├── inventario.ps1              # coleta dados, roda em cada máquina
│   ├── consolidar.ps1              # une os CSVs individuais
│   ├── rodar_inventario.bat        # disparador usado pela GPO
│   ├── config.local.ps1.example    # modelo de config local (PowerShell)
│   └── config.local.bat.example    # modelo de config local (bat)
├── .gitignore
└── README.md
```

## Implantação via GPO (resumo)

1. Coloque `inventario.ps1` e `consolidar.ps1` na pasta de rede compartilhada (ex: `\\servidor\compart\Script\inventario\`), com permissão de leitura para "Authenticated Users"/"Domain Computers" e escrita apenas na subpasta `dados\`.
2. No **Editor de Gerenciamento de Diretivas de Grupo**: `Configuração do Computador → Políticas → Configurações do Windows → Scripts → Logon` (ou script de inicialização, dependendo de quando você quer disparar), adicione `rodar_inventario.bat` como script.
3. Vincule a GPO à(s) OU(s) desejada(s).
4. Configure uma tarefa agendada (Task Scheduler) num servidor com acesso à pasta de rede para rodar `consolidar.ps1` periodicamente (ex: diariamente).
5. Configure a importação do `consolidado.csv` para o banco de dados de sua escolha, usando `HOSTNAME` + `MAC ADDRESS` como chave de identificação dos equipamentos.

## Nota sobre uma inconsistência corrigida

No `consolidar.ps1` original, a deduplicação usava `Sort-Object DATA_INVENTARIO`, mas a coluna gerada pelo `inventario.ps1` se chama `DATA DO INVENTARIO` — como os nomes não batiam, o `Sort-Object` não fazia nada e a ordem de deduplicação ficava indefinida. Isso foi corrigido nesta versão para usar o nome de coluna correto (`'DATA DO INVENTARIO'`), garantindo que o registro mais recente por máquina seja sempre o mantido.

## Segurança / privacidade

- Nenhum caminho de rede, IP ou nome de software interno real da empresa original permanece neste repositório.
- Trate o `consolidado.csv` e a pasta `dados\` como dados sensíveis (inventário de parque de máquinas, usuários, versões de sistema) — não commite esses arquivos no Git. O `.gitignore` já cobre isso, mas vale reforçar operacionalmente.
- Se você for rodar isso numa organização real, revise as permissões da pasta de rede: idealmente cada máquina só deveria conseguir criar/sobrescrever o próprio arquivo `HOSTNAME.csv`, não ler ou apagar os das outras.
