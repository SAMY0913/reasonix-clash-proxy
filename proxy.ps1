# Reasonix Clash Proxy v1.0
# 支持 Mihomo Party / Clash Verge Rev / Clash for Windows / 独立 mihomo
# 用法: powershell -File proxy.ps1 [start|stop|status|test|restart|tun|simple|node]

param([string]$Action="status",[string]$Node,[switch]$Tun)

$d=Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath=Join-Path $d "proxy.json"
if(-not(Test-Path $configPath)){$configPath=Join-Path $d "..\proxy.json"}
if(-not(Test-Path $configPath)){Write-Host "ERROR: proxy.json not found";exit 1}
$c=Get-Content $configPath -Raw|ConvertFrom-Json

# ===== 配置 =====
function Resolve-PathOr($v,$fallback){
    if($v -and $v -ne 'auto' -and (Test-Path $v)){return $v}
    # 自动发现：尝试常见 Clash 客户端安装路径
    $tryCore=@()
    $tryCore+=(Join-Path $env:LOCALAPPDATA 'Programs\mihomo-party\resources\sidecar\mihomo.exe')
    $tryCore+=(Join-Path ${env:ProgramFiles} 'Mihomo Party\resources\sidecar\mihomo.exe')
    $tryCore+=(Join-Path $env:LOCALAPPDATA 'Programs\clash-verge-rev\resources\sidecar\mihomo.exe')
    $tryCore+=(Join-Path ${env:ProgramFiles} 'Clash Verge Rev\resources\sidecar\mihomo.exe')
    $tryCore+=(Join-Path ${env:ProgramFiles} 'mihomo\mihomo.exe')
    $tryCore+=(Join-Path $env:USERPROFILE '.mihomo\mihomo.exe')
    foreach($t in $tryCore){if(Test-Path $t){return $t}}
    return $fallback
}
function Resolve-Config($workDir,$fallback){
    # 尝试从 Mihomo Party / Clash Verge Rev 的 profile.yaml 找活跃 profile
    $tryProfiles=@(
        "$env:APPDATA\mihomo-party\profile.yaml",
        "$env:APPDATA\io.github.clash-verge-rev.clash-verge-rev\profile.yaml"
    )
    foreach($pf in $tryProfiles){
        if(Test-Path $pf){
            $pydata=Get-Content $pf -Raw
            if($pydata -match 'current:\s*(\S+)'){
                $profileId=$Matches[1]
                $cfgPath=Join-Path (Split-Path $pf) "profiles\$profileId.yaml"
                if(Test-Path $cfgPath){return (Resolve-Path $cfgPath).Path}
            }
        }
    }
    return $fallback
}

$CLASH_CORE   = Resolve-PathOr $c.clash_core "$env:ProgramFiles\mihomo\mihomo.exe"
# 回退：先试 Mihomo Party，再试 Clash Verge Rev，最后试通用路径
$CLASH_WORK = $c.clash_work_dir
if(-not $CLASH_WORK -or $CLASH_WORK -eq 'auto'){
    if(Test-Path "$env:APPDATA\mihomo-party\work"){$CLASH_WORK="$env:APPDATA\mihomo-party\work"}
    elseif(Test-Path "$env:APPDATA\io.github.clash-verge-rev.clash-verge-rev\work"){$CLASH_WORK="$env:APPDATA\io.github.clash-verge-rev.clash-verge-rev\work"}
    elseif(Test-Path "$env:USERPROFILE\.config\clash"){$CLASH_WORK="$env:USERPROFILE\.config\clash"}
    else{$CLASH_WORK="$env:USERPROFILE\.config\clash"}
}
$CLASH_CONFIG = Resolve-Config $CLASH_WORK (Join-Path $CLASH_WORK "config.yaml")
$PROXY_HOST   = if($c.proxy_host){$c.proxy_host}else{"127.0.0.1"}
$PROXY_PORT   = if($c.proxy_port){$c.proxy_port}else{7890}
$API_PORT     = if($c.api_port){$c.api_port}else{9090}
$API_SECRET   = if($c.api_secret){$c.api_secret}else{""}
$TEST_URL     = if($c.test_url){$c.test_url}else{"https://www.google.com"}
$TEST_TIMEOUT = if($c.test_timeout){$c.test_timeout}else{5}
$DEFAULT_GROUP= if($c.default_group){$c.default_group}else{"GLOBAL"}
$DEFAULT_NODE = if($c.default_node -and $c.default_node -ne 'auto'){$c.default_node}else{""}

$curlOk=$null -ne (Get-Command curl.exe -ErrorAction SilentlyContinue)

# ===== API =====
function Call-Api($Method="GET",$Path,$Body){
    $uri="http://${PROXY_HOST}:${API_PORT}${Path}"
    $curlArgs=@('-s','--connect-timeout','5')
    if($Method -eq 'PUT'){$curlArgs+='-X';$curlArgs+='PUT'}
    if($Body){$curlArgs+='-H';$curlArgs+='Content-Type: application/json';$curlArgs+='-d';$curlArgs+=$Body}
    if($API_SECRET){$curlArgs+='-H';$curlArgs+="Authorization: Bearer $API_SECRET"}
    $curlArgs+=$uri
    $o=& curl.exe $curlArgs 2>&1|Out-String
    if($LASTEXITCODE -ne 0){return $null}
    return $o.Trim()
}
function Api-Get($P){$r=Call-Api -Path $P;if(-not$r){return $null};try{$r|ConvertFrom-Json}catch{return $null}}
function ApiReady{return($null -ne (Api-Get "/version"))}

function SetNode($G,$N){
    if(-not$G){$G=$DEFAULT_GROUP};if(-not$N){return}
    Write-Host "[api] Switching [$G] -> [$N] ..."
    Call-Api -Method PUT -Path "/proxies/$G" -Body "{`"name`":`"$N`"}"|Out-Null
    Start-Sleep -Milliseconds 500
    $r=& curl.exe -s --connect-timeout 5 "http://${PROXY_HOST}:${API_PORT}/proxies/$G" 2>&1|Out-String
    if($r -match '"now":"([^"]+)"'){Write-Host "[api] Node: $($Matches[1])"}
}

function ShowNodes($G){
    if(-not$G){$G=$DEFAULT_GROUP}
    $r=& curl.exe -s --connect-timeout 5 "http://${PROXY_HOST}:${API_PORT}/proxies/$G" 2>&1|Out-String
    if(-not$r){Write-Host "[api] Cannot reach API";return}
    if($r -match '"now":"([^"]+)"'){Write-Host "Current: $($Matches[1])"}
    Write-Host "Available:"
    if($r -match '"all":\[(.*?)\]'){$Matches[1] -split '","'|%{$n=$_ -replace '^\[?"|"\]?$','' -replace '"','';if($n){Write-Host "  - $n"}}}
}

# ===== 核心 =====
function Running{
    $p=Get-Process -Name "mihomo" -ErrorAction SilentlyContinue
    if(-not$p){return $false}
    $c=Test-NetConnection $PROXY_HOST -Port $PROXY_PORT -WarningAction SilentlyContinue -ErrorAction SilentlyContinue
    return($c -and $c.TcpTestSucceeded)
}
function DirectOk{if(-not$script:curlOk){return $false};curl.exe -sI --connect-timeout $TEST_TIMEOUT $TEST_URL 2>&1|Out-Null;return($LASTEXITCODE -eq 0)}
function ProxyOk{if(-not$script:curlOk){return $false};curl.exe -x "http://${PROXY_HOST}:${PROXY_PORT}" -sI --connect-timeout $TEST_TIMEOUT $TEST_URL 2>&1|Out-Null;return($LASTEXITCODE -eq 0)}

function ProxyOn{
    $r="HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
    Set-ItemProperty -Path $r -Name ProxyServer -Value "${PROXY_HOST}:${PROXY_PORT}"
    Set-ItemProperty -Path $r -Name ProxyEnable -Value 1
    Write-Host "[proxy] System proxy ENABLED -> ${PROXY_HOST}:${PROXY_PORT}"
}
function ProxyOff{
    Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings" -Name ProxyEnable -Value 0
    Write-Host "[proxy] System proxy DISABLED"
}
function StartCore{
    if(-not(Test-Path $CLASH_CORE)){Write-Host "[proxy] ERROR: Core not found: $CLASH_CORE";Write-Host "[proxy] Set 'clash_core' in proxy.json";exit 1}
    if(-not(Test-Path $CLASH_CONFIG)){Write-Host "[proxy] ERROR: Config not found: $CLASH_CONFIG";exit 1}
    $cn=Split-Path -Leaf $CLASH_CONFIG
    Write-Host "[proxy] Core  : $(Split-Path -Leaf $CLASH_CORE)"
    Write-Host "[proxy] Config: $cn"
    if($Tun){Write-Host "[proxy] TUN mode..."}
    $sa=@{FilePath=$CLASH_CORE;ArgumentList="-d `"$CLASH_WORK`" -f `"$CLASH_CONFIG`"";WindowStyle="Hidden"}
    if($Tun){$sa['Verb']="RunAs"}
    Start-Process @sa
    $t=0;while($t -lt 15){Start-Sleep 1;$t++
        $c=Test-NetConnection $PROXY_HOST -Port $PROXY_PORT -WarningAction SilentlyContinue -ErrorAction SilentlyContinue
        if($c -and $c.TcpTestSucceeded){Write-Host "[proxy] Port ready: ${PROXY_HOST}:${PROXY_PORT} (${t}s)";break}
        if($t%3 -eq 0){Write-Host "[proxy] Waiting... (${t}s)"}
    }
    if($t -lt 15){$a=0;while($a -lt 10){Start-Sleep 1;$a++;if(ApiReady){Write-Host "[api]  API ready: ${API_PORT} (${a}s)";break}}}
}
function StopCore{
    $p=Get-Process -Name "mihomo" -ErrorAction SilentlyContinue
    if($p){Stop-Process -Name "mihomo" -Force -ErrorAction SilentlyContinue;Start-Sleep -Milliseconds 500
        if(Get-Process -Name "mihomo" -ErrorAction SilentlyContinue){Write-Host "[proxy] Mihomo still running (admin needed)"}
        else{Write-Host "[proxy] Mihomo stopped"}
    }else{Write-Host "[proxy] Mihomo not running"}
}
function FullStart{
    if(-not(Running)){StartCore}else{Write-Host "[proxy] Mihomo already running"}
    ProxyOn
    if($DEFAULT_NODE -and (ApiReady)){SetNode -G $DEFAULT_GROUP -N $DEFAULT_NODE}
}

# ===== 主逻辑 =====
switch($Action){
"start"  {FullStart}
"tun"    {$Tun=$true;FullStart}
"stop"   {ProxyOff;StopCore}
"restart"{ProxyOff;StopCore;Start-Sleep 2;FullStart}
"simple" {if(-not(Running)){Write-Host "[proxy] Mihomo NOT running. Use 'start'.";exit 1}
          $on=(Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings").ProxyEnable
          if($on -eq 1){Write-Host "[proxy] Already ON."}else{ProxyOn}}
"node"   {if(-not(ApiReady)){Write-Host "[api] Not ready.";exit 1}
          if($Node){SetNode -G $DEFAULT_GROUP -N $Node}else{ShowNodes -G $DEFAULT_GROUP}}
"status" {
    Write-Host "=== Reasonix Clash Proxy ==="
    Write-Host "Core  : $CLASH_CORE"
    Write-Host "Config: $CLASH_CONFIG"
    Write-Host "Port  : ${PROXY_HOST}:${PROXY_PORT}  |  API: ${API_PORT}"
    if($DEFAULT_NODE){Write-Host "Node  : $DEFAULT_NODE"}
    Write-Host ""
    if(Running){
        Write-Host "[proxy] Mihomo: RUNNING"
        $on=(Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings").ProxyEnable
        Write-Host "[proxy] System proxy: $(if($on -eq 1){'ON'}else{'OFF'})"
        if(ApiReady){
            $ver=Api-Get "/version";if($ver.version){Write-Host "[api]  $($ver.version)"}
            $r=& curl.exe -s --connect-timeout 5 "http://${PROXY_HOST}:${API_PORT}/proxies/$DEFAULT_GROUP" 2>&1|Out-String
            if($r -match '"now":"([^"]+)"'){Write-Host "[api]  Node: $($Matches[1])"}
        }
    }else{Write-Host "[proxy] Mihomo: NOT running"}
    Write-Host "";Write-Host "[test] Direct to $TEST_URL ..."
    if(DirectOk){Write-Host "[test] Direct: OK"}else{Write-Host "[test] Direct: FAILED — proxy needed"}
}
"test"   {
    Write-Host "[test] Direct to $TEST_URL ..."
    if(DirectOk){Write-Host "[test] Direct OK.";exit 0}
    Write-Host "[test] Direct FAILED."
    if(-not(Running)){Write-Host "[proxy] Starting...";FullStart}
    Write-Host "[test] Via proxy..."
    if(ProxyOk){Write-Host "[test] Proxy OK."}else{Write-Host "[test] Proxy ALSO FAILED.";exit 1}
}
default  {
    Write-Host "Reasonix Clash Proxy — Universal Clash Launcher for Reasonix"
    Write-Host "Usage: proxy.ps1 [start|stop|status|test|restart|tun|simple|node]"
}
}
