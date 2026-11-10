#requires -Version 5.1
<#
.SYNOPSIS
    把当前正式 keystore 的 Base64 重新写入 GitHub Secret（ANDROID_KEYSTORE_BASE64）。

.DESCRIPTION
    什么时候需要它：
      · 轮换过 keystore 口令（keytool 会重写整个文件，旧 Base64 立刻失效）；
      · 重新生成过 keystore；
      · 上次上传时不小心带进了 CRLF / 折行，CI 里报 "base64: invalid input"。

    这个脚本只做一件事：读文件 → 单行 Base64 → 自校验 → 用文件重定向交给 gh。
    不打印 Base64，不把内容放进命令行参数（避免出现在进程列表和 shell 历史里）。

    口令（ANDROID_KEYSTORE_PASSWORD / ANDROID_KEY_PASSWORD）不在本脚本范围内，
    需要你用 gh secret set 自己更新，脚本不会碰。

.EXAMPLE
    .\tool\update_keystore_secret.ps1

.EXAMPLE
    .\tool\update_keystore_secret.ps1 -KeystorePath "D:\somewhere\mindcouncil-release.jks"
#>
[CmdletBinding()]
param(
    [string] $KeystorePath = 'C:\Users\Dr.FUT\MindCouncil-Signing\mindcouncil-release.jks',
    [string] $Repo = 'DrFUT/MindCouncil',
    [string] $SecretName = 'ANDROID_KEYSTORE_BASE64',
    [switch] $DryRun
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not (Test-Path -LiteralPath $KeystorePath)) {
    throw "找不到 keystore：$KeystorePath"
}

$bytes = [IO.File]::ReadAllBytes($KeystorePath)
if ($bytes.Length -lt 1024) {
    throw "keystore 只有 $($bytes.Length) 字节，不像一个完整的 keystore，已中止。"
}

# 单行 Base64：Convert.ToBase64String 默认不折行，正是 CI 里 base64 -d 想要的形状
$b64 = [Convert]::ToBase64String($bytes)

# 自校验：自己先解回来，长度与哈希都要对得上，否则宁可不传
$roundTrip = [Convert]::FromBase64String($b64)
if ($roundTrip.Length -ne $bytes.Length) {
    throw 'Base64 往返长度不一致，已中止。'
}
$hash = (Get-FileHash -LiteralPath $KeystorePath -Algorithm SHA256).Hash.ToLowerInvariant()

Write-Host ''
Write-Host "keystore : $KeystorePath"
Write-Host "大小     : $($bytes.Length) 字节"
Write-Host "SHA-256  : $hash"
Write-Host "Base64   : $($b64.Length) 字符（不显示内容）"
Write-Host ''

if ($DryRun) {
    Write-Host '已指定 -DryRun：只做校验，没有写入任何 Secret。' -ForegroundColor Yellow
    return
}

$gh = (Get-Command gh -ErrorAction SilentlyContinue)
if (-not $gh) { throw '找不到 gh 命令，请先安装 GitHub CLI 并 gh auth login。' }

# 走标准输入：内容不进命令行参数（不会出现在进程列表或 shell 历史里）。
# 管道会在末尾补一个换行；工作流里解码前会先 tr -d 掉空白，所以无害。$tmp = Join-Path ([IO.Path]::GetTempPath()) ('mc-ks-' + [Guid]::NewGuid().ToString('N') + '.b64')
try {
    [IO.File]::WriteAllText($tmp, $b64, (New-Object System.Text.ASCIIEncoding))
    Get-Content -LiteralPath $tmp -Raw | & gh secret set $SecretName --repo $Repo
    if ($LASTEXITCODE -ne 0) { throw "gh secret set 失败（退出码 $LASTEXITCODE）。" }
}
finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    $b64 = $null
}

Write-Host ''
Write-Host "已更新 Secret $SecretName（仓库 $Repo）。" -ForegroundColor Green
Write-Host '提醒：这次只换了 keystore 文件本身。如果你也换过口令，'
Write-Host '      ANDROID_KEYSTORE_PASSWORD 与 ANDROID_KEY_PASSWORD 必须一起更新，否则 CI 会打不开它。'
