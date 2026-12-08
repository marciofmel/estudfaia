# INICIAR-TUDO.ps1
# Liga a plataforma ConcursosAI inteira de uma vez:
#   Docker -> Evolution API (WhatsApp) -> backend (8000) -> tunel Cloudflare -> Render
#
# Uso:
#   .\INICIAR-TUDO.ps1              (liga tudo e atualiza o site publico)
#   .\INICIAR-TUDO.ps1 -SemRender   (nao mexe no Render, so local)

param(
    [switch]$SemRender
)

$Projeto        = "C:\Users\Marcio\Downloads\concursos-saas"
$PortaBackend   = 8000
$PortaEvolution = 8081
$EvolutionKey   = "concursos123"
$Cloudflared    = "C:\Program Files (x86)\cloudflared\cloudflared.exe"
$TempDir        = "C:\Users\Marcio\AppData\Local\Temp\opencode"

function Escrever($msg, $cor = "Cyan") { Write-Host "  $msg" -ForegroundColor $cor }
function Titulo($msg) { Write-Host "" ; Write-Host "=== $msg ===" -ForegroundColor Yellow }

if (-not (Test-Path $TempDir)) { New-Item -ItemType Directory -Path $TempDir -Force | Out-Null }

# ---------------------------------------------------------------- 1. Docker
Titulo "1/5 Docker"

$versao = (docker version --format "{{.Server.Version}}" 2>&1 | Out-String).Trim()
$engineOk = $versao -match "^\d+\.\d+"

if (-not $engineOk) {
    Escrever "Docker parado. Abrindo o Docker Desktop..." "Yellow"
    $exe = "C:\Program Files\Docker\Docker\Docker Desktop.exe"
    if (-not (Test-Path $exe)) {
        Escrever "Docker Desktop nao encontrado em $exe" "Red"
        exit 1
    }
    Start-Process $exe
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 10
        $versao = (docker version --format "{{.Server.Version}}" 2>&1 | Out-String).Trim()
        if ($versao -match "^\d+\.\d+") { $engineOk = $true; break }
        Escrever "aguardando o motor do Docker ($(($i+1)*10)s)"
    }
}

if (-not $engineOk) {
    Escrever "Docker nao subiu. Abra o Docker Desktop manualmente e rode de novo." "Red"
    exit 1
}
Escrever "Docker pronto (versao $versao)" "Green"

# ------------------------------------------------------- 2. Containers Evolution
Titulo "2/5 Evolution API (WhatsApp)"

$existentes = docker ps -a --format "{{.Names}}" 2>&1 | Out-String
if ($existentes -notmatch "concursos-evolution-db") {
    Escrever "Containers nao existem. Criando com docker compose..."
    Set-Location $Projeto
    docker compose up -d 2>&1 | Out-Null
} else {
    $rodando = docker ps --format "{{.Names}}" 2>&1 | Out-String
    foreach ($c in @("concursos-evolution-db", "concursos-evolution")) {
        if ($rodando -notmatch [regex]::Escape($c)) {
            Escrever "iniciando $c"
            docker start $c 2>&1 | Out-Null
        }
    }
}

$evolutionOk = $false
for ($i = 0; $i -lt 24; $i++) {
    try {
        $r = Invoke-WebRequest "http://localhost:$PortaEvolution/" -Headers @{ apikey = $EvolutionKey } -UseBasicParsing -TimeoutSec 5
        if ($r.Content -match '"status":200') { $evolutionOk = $true; break }
    } catch { }
    Escrever "aguardando a Evolution iniciar ($(($i+1)*5)s)"
    Start-Sleep -Seconds 5
}

if (-not $evolutionOk) {
    Escrever "Evolution nao respondeu. Reiniciando o container..." "Yellow"
    docker restart concursos-evolution 2>&1 | Out-Null
    Start-Sleep -Seconds 45
    try {
        $r = Invoke-WebRequest "http://localhost:$PortaEvolution/" -Headers @{ apikey = $EvolutionKey } -UseBasicParsing -TimeoutSec 5
        if ($r.Content -match '"status":200') { $evolutionOk = $true }
    } catch { }
}

if ($evolutionOk) { Escrever "Evolution online na porta $PortaEvolution" "Green" }
else { Escrever "Evolution continua fora. Ver: docker logs concursos-evolution" "Red" }

# --------------------------------------------------------------- 3. Backend
Titulo "3/5 Backend (porta $PortaBackend)"

$ocupada = Get-NetTCPConnection -LocalPort $PortaBackend -State Listen -ErrorAction SilentlyContinue
if ($ocupada) {
    $dono = (Get-Process -Id $ocupada.OwningProcess -ErrorAction SilentlyContinue).ProcessName
    if ($dono -match "python") {
        Escrever "backend ja esta rodando (python), mantendo" "Green"
    } else {
        Escrever "porta $PortaBackend ocupada por '$dono'. Abortando para nao conflitar." "Red"
        exit 1
    }
} else {
    Start-Process -FilePath "python" `
                  -ArgumentList "-m","uvicorn","main:app","--host","0.0.0.0","--port","$PortaBackend" `
                  -WorkingDirectory "$Projeto\backend\src" -WindowStyle Minimized
    Start-Sleep -Seconds 12
}

try {
    $h = Invoke-WebRequest "http://localhost:$PortaBackend/health" -UseBasicParsing -TimeoutSec 10
    Escrever "Backend OK: $($h.Content)" "Green"
} catch {
    Escrever "Backend nao respondeu em $PortaBackend" "Red"
}

# --------------------------------------------------------------- 4. Tunel
Titulo "4/5 Tunel Cloudflare (WhatsApp publico)"

$urlTunel = $null

if (Test-Path $Cloudflared) {
    $logFile  = "$TempDir\tunel-atual.log"
    $erroFile = "$TempDir\tunel-erro.log"
    Remove-Item $logFile, $erroFile -ErrorAction SilentlyContinue

    Start-Process -FilePath $Cloudflared `
                  -ArgumentList "tunnel","--url","http://localhost:$PortaEvolution","--no-autoupdate" `
                  -RedirectStandardOutput $logFile -RedirectStandardError $erroFile -WindowStyle Hidden

    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Seconds 4
        foreach ($arq in @($erroFile, $logFile)) {
            if (Test-Path $arq) {
                $m = Select-String -Path $arq -Pattern "https://[a-z0-9-]+\.trycloudflare\.com" | Select-Object -First 1
                if ($m) { $urlTunel = [regex]::Match($m.Line, "https://[a-z0-9-]+\.trycloudflare\.com").Value; break }
            }
        }
        if ($urlTunel) { break }
    }
}

if ($urlTunel) { Escrever "Tunel: $urlTunel" "Green" }
else { Escrever "Nao consegui criar o tunel. WhatsApp funcionara so no local." "Yellow" }

# --------------------------------------------------------------- 5. Render
Titulo "5/5 Site publico (Render)"

if ((-not $SemRender) -and $urlTunel) {
    $chave = "$Projeto\render.key"
    if (Test-Path $chave) {
        $linhas    = Get-Content $chave
        $apiKey    = $linhas[0].Trim()
        $serviceId = $linhas[1].Trim()
        $headers   = @{ Authorization = "Bearer $apiKey"; "Content-Type" = "application/json" }
        try {
            $corpo = ConvertTo-Json -InputObject @(@{ key = "EVOLUTION_API_URL"; value = $urlTunel }) -Depth 5
            Invoke-RestMethod -Uri "https://api.render.com/v1/services/$serviceId/env-vars" -Method Put -Headers $headers -Body $corpo | Out-Null
            try {
                Invoke-RestMethod -Uri "https://api.render.com/v1/services/$serviceId/deploys" -Method Post -Headers $headers -Body "{}" | Out-Null
            } catch { }
            Escrever "Render atualizado com a nova URL do tunel." "Green"
            Escrever "Aguarde ~2 min pelo redeploy: https://concursosai.onrender.com" "Green"
        } catch {
            Escrever "Falha ao atualizar o Render: $($_.Exception.Message)" "Red"
            Escrever "Atualize manualmente: EVOLUTION_API_URL = $urlTunel" "Yellow"
        }
    } else {
        Escrever "render.key nao encontrado, pulando atualizacao automatica." "Yellow"
        Escrever "Atualize no painel: EVOLUTION_API_URL = $urlTunel" "Yellow"
    }
}

# ------------------------------------------------------------------ resumo
Titulo "Pronto"
Escrever "App local ........ http://localhost:$PortaBackend"
Escrever "Perfil/WhatsApp .. http://localhost:$PortaBackend/perfil"
Escrever "Site publico ..... https://concursosai.onrender.com"
if ($urlTunel) { Escrever "Tunel WhatsApp ... $urlTunel" }
Write-Host ""
Escrever "Abra /perfil e clique em 'Conectar WhatsApp'. O QR vale ~40s." "Yellow"
