# 主脑议会 · GitHub Actions 发布密钥配置助手（v0.4.0）
#
# 用途：把项目外的 keystore 与发行 token 一次性写入 GitHub Secrets/Variables。
#
# 安全约定：
#   * 本脚本**不含任何密钥字面量**，所有值都在运行时从文件读取；
#   * 口令从不回显、从不写日志、从不写入磁盘副本（Base64 临时文件用完即删）；
#   * 只对指定仓库操作，不改账户级设置。
#
# 用法：
#   pwsh -File tool/setup_release_secrets.ps1                 # 交互确认
#   pwsh -File tool/setup_release_secrets.ps1 -Force           # 跳过确认
#   pwsh -File tool/setup_release_secrets.ps1 -Repo DrFUT/MindCouncil -SigningDir C:\path\to\signing

[CmdletBinding()]
param(
    [string]$Repo = 'DrFUT/MindCouncil',
    [string]$SigningDir = (Join-Path $env:USERPROFILE 'MindCouncil-Signing'),
    [string]$ExpectedCertSha256 = 'fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

function Fail($message) {
    Write-Host "错误：$message" -ForegroundColor Red
    exit 1
}

function Info($message) {
    Write-Host "  $message" -ForegroundColor DarkGray
}

# ── 0. 前置检查 ────────────────────────────────────────────────
$gh = Get-Command gh -ErrorAction SilentlyContinue
if (-not $gh) { Fail '找不到 gh 命令，请先安装 GitHub CLI。' }

$auth = (& gh auth status 2>&1) -join "`n"
if ($auth -notmatch 'Logged in') { Fail "gh 未登录，请先运行 gh auth login。`n$auth" }

$keystore = Join-Path $SigningDir 'mindcouncil-release.jks'
$passwordFile = Join-Path $SigningDir 'keystore-password.txt'
$keyProperties = Join-Path $SigningDir 'key.properties'

foreach ($path in @($keystore, $passwordFile)) {
    if (-not (Test-Path $path)) { Fail "找不到文件：$path" }
}

$password = ([IO.File]::ReadAllText($passwordFile)).Trim()
if ([string]::IsNullOrWhiteSpace($password)) { Fail '口令文件为空。' }

$alias = 'mindcouncil'
if (Test-Path $keyProperties) {
    $line = (Get-Content $keyProperties | Where-Object { $_ -match '^keyAlias=' } | Select-Object -First 1)
    if ($line) { $alias = ($line -replace '^keyAlias=', '').Trim() }
}

# ── 1. 展示将要做什么（不含任何值） ────────────────────────────
Write-Host ''
Write-Host '即将写入以下配置：' -ForegroundColor Cyan
Info "仓库            : $Repo"
Info "keystore        : $keystore（$((Get-Item $keystore).Length) 字节）"
Info "别名            : $alias"
Info "口令            : 已从文件读取（长度 $($password.Length)，不显示）"
Info "Secret 1        : ANDROID_KEYSTORE_BASE64"
Info "Secret 2        : ANDROID_KEYSTORE_PASSWORD"
Info "Secret 3        : ANDROID_KEY_ALIAS"
Info "Secret 4        : ANDROID_KEY_PASSWORD"
Info "Secret 5        : RELEASES_REPO_TOKEN（需要你交互粘贴）"
Info "Variable        : EXPECTED_CERT_SHA256 = $ExpectedCertSha256"
Info "临时 Base64 文件: 写入 %TEMP% 后立即删除"
Write-Host ''

if (-not $Force) {
    $answer = Read-Host '确认继续？输入 yes 继续，其它任意键取消'
    if ($answer -ne 'yes') {
        Write-Host '已取消，未做任何修改。' -ForegroundColor Yellow
        exit 0
    }
}

# ── 2. 上传 keystore 的 Base64（经临时文件，不经过命令行参数） ──
$tempB64 = Join-Path $env:TEMP ("mc_keystore_{0}.b64" -f ([guid]::NewGuid().ToString('N')))
try {
    [Convert]::ToBase64String([IO.File]::ReadAllBytes($keystore)) |
        Set-Content -Encoding ascii -NoNewline $tempB64
    & gh secret set ANDROID_KEYSTORE_BASE64 --repo $Repo < $tempB64
    if ($LASTEXITCODE -ne 0) { Fail '写入 ANDROID_KEYSTORE_BASE64 失败。' }
    Write-Host '  [1/6] ANDROID_KEYSTORE_BASE64 已写入' -ForegroundColor Green
} finally {
    if (Test-Path $tempB64) { Remove-Item $tempB64 -Force }
    Info '  临时 Base64 文件已删除'
}

# ── 3. 口令与别名（经 stdin，不经过命令行参数） ─────────────────
$password | & gh secret set ANDROID_KEYSTORE_PASSWORD --repo $Repo
if ($LASTEXITCODE -ne 0) { Fail '写入 ANDROID_KEYSTORE_PASSWORD 失败。' }
Write-Host '  [2/6] ANDROID_KEYSTORE_PASSWORD 已写入' -ForegroundColor Green

$alias | & gh secret set ANDROID_KEY_ALIAS --repo $Repo
if ($LASTEXITCODE -ne 0) { Fail '写入 ANDROID_KEY_ALIAS 失败。' }
Write-Host '  [3/6] ANDROID_KEY_ALIAS 已写入' -ForegroundColor Green

$password | & gh secret set ANDROID_KEY_PASSWORD --repo $Repo
if ($LASTEXITCODE -ne 0) { Fail '写入 ANDROID_KEY_PASSWORD 失败。' }
Write-Host '  [4/6] ANDROID_KEY_PASSWORD 已写入' -ForegroundColor Green

# ── 4. 发行仓库 token（必须由用户交互粘贴） ─────────────────────
Write-Host ''
Write-Host '  下一步需要 fine-grained PAT：' -ForegroundColor Yellow
Info '只对 DrFUT/MindCouncil-Releases 授予 Contents: Read and write'
Info '不要使用账户级 OAuth token（gh auth token 那个）'
& gh secret set RELEASES_REPO_TOKEN --repo $Repo
if ($LASTEXITCODE -ne 0) { Fail '写入 RELEASES_REPO_TOKEN 失败。' }
Write-Host '  [5/6] RELEASES_REPO_TOKEN 已写入' -ForegroundColor Green

# ── 5. 固定指纹（Variable，非机密） ────────────────────────────
& gh variable set EXPECTED_CERT_SHA256 --repo $Repo --body $ExpectedCertSha256
if ($LASTEXITCODE -ne 0) { Fail '写入 EXPECTED_CERT_SHA256 失败。' }
Write-Host '  [6/6] EXPECTED_CERT_SHA256 已写入' -ForegroundColor Green

# ── 6. 汇总 ───────────────────────────────────────────────────
Write-Host ''
Write-Host '完成。建议立刻跑一次 dry-run 验证：' -ForegroundColor Cyan
Info "gh workflow run release.yml --repo $Repo -f version=0.5.0 -f version_code=6 -f dry_run=true"
Info "gh run watch --repo $Repo"
Write-Host ''
Write-Host '重点核对日志里的这一行必须是：' -ForegroundColor Cyan
Info "证书 SHA-256=$ExpectedCertSha256"
Write-Host '如果显示 78428665…（历史 debug）或 afff71eb…（runner 临时证书），' -ForegroundColor Yellow
Write-Host '说明 keystore 没有被正确还原，绝不能改成正式发布。' -ForegroundColor Yellow
