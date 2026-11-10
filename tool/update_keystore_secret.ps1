#requires -Version 5.1
<#
.SYNOPSIS
    把当前正式 keystore 的 Base64 重新写入 GitHub Secret（ANDROID_KEYSTORE_BASE64）。

.DESCRIPTION
    什么时候需要它：
      · 轮换过 keystore 口令（keytool 会重写整个文件，旧 Base64 立刻失效）；
      · 重新生成过 keystore；
      · 上次上传时不小心带进了 CRLF / 折行 / 说明文字，CI 里报 "base64: invalid input"。

    流程：读文件 → 单行 Base64 → 解码回读并比对长度与 SHA-256 → 经标准输入交给 gh。
    Base64 不打印、不进命令行参数、不写进日志。

    口令（ANDROID_KEYSTORE_PASSWORD / ANDROID_KEY_PASSWORD）不在本脚本范围内，
    需要你自己用 gh secret set 更新，脚本不会碰。

.PARAMETER DryRun
    只做读取与校验，不写任何 Secret。

.PARAMETER SelfTest
    只跑脚本自身的逻辑检查（往返校验、拒绝过小文件、清理不掩盖异常），不碰 keystore、不碰 GitHub。

.EXAMPLE
    .\tool\update_keystore_secret.ps1 -DryRun

.EXAMPLE
    .\tool\update_keystore_secret.ps1 -SelfTest

.EXAMPLE
    .\tool\update_keystore_secret.ps1
#>
[CmdletBinding()]
param(
    [string] $KeystorePath = 'C:\Users\Dr.FUT\MindCouncil-Signing\mindcouncil-release.jks',
    [string] $Repo = 'DrFUT/MindCouncil',
    [string] $SecretName = 'ANDROID_KEYSTORE_BASE64',
    [switch] $DryRun,
    [switch] $SelfTest
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# ---------------------------------------------------------------- 函数

function ConvertTo-VerifiedBase64 {
    <#
        读文件 → 单行 Base64 → 立刻解码回读，长度与 SHA-256 都要对得上。
        对不上就抛错：宁可不上传，也不能拿一份错的覆盖掉 Secret。
    #>
    param([Parameter(Mandatory = $true)][string] $Path)

    if (-not (Test-Path -LiteralPath $Path)) { throw "找不到文件：$Path" }

    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 1024) {
        throw "文件只有 $($bytes.Length) 字节，不像一个完整的 keystore，已中止。"
    }

    # Convert.ToBase64String 默认不折行，正是 CI 里 base64 -d 想要的形状
    $b64 = [Convert]::ToBase64String($bytes)

    # 回读校验：先解码，再比长度、比哈希
    $back = [Convert]::FromBase64String($b64)
    if ($back.Length -ne $bytes.Length) {
        throw "Base64 往返长度不一致（$($back.Length) vs $($bytes.Length)），已中止。"
    }

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $srcHash = ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
        $backHash = ([BitConverter]::ToString($sha.ComputeHash($back))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
    if ($backHash -ne $srcHash) {
        throw "Base64 往返 SHA-256 不一致（$srcHash vs $backHash），已中止：编码环节有问题，不能拿去覆盖 Secret。"
    }

    return [pscustomobject]@{
        Base64 = $b64
        Sha256 = $srcHash
        Size   = $bytes.Length
        Chars  = $b64.Length
    }
}

function Send-SecretToGitHub {
    <#
        经标准输入把 Base64 交给 gh，内容不进命令行参数。
        临时文件清理包在自己的 try/catch 里：清理失败只警告，绝不覆盖真正的异常。
    #>
    param(
        [Parameter(Mandatory = $true)][string] $Base64,
        [Parameter(Mandatory = $true)][string] $Name,
        [Parameter(Mandatory = $true)][string] $Repo,
        [string] $GhCommand = 'gh'
    )

    # 先给初值。少了这一行，一旦下面第一句就失败，finally 里读 $tmp 会再抛一次，
    # 把真正的错误盖成「变量 $tmp 未设置」——2026-11-10 就是这么被误导的。
    $tmp = $null
    try {
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('mc-ks-' + [guid]::NewGuid().ToString('N') + '.b64')
        [IO.File]::WriteAllText($tmp, $Base64, (New-Object System.Text.ASCIIEncoding))

        # 走标准输入：内容不进 argv，也不会进 shell 历史。
        # 管道会在末尾补一个换行；release.yml 解码前会先 tr -d ' \t\r\n'，所以无害。
        Get-Content -LiteralPath $tmp -Raw | & $GhCommand secret set $Name --repo $Repo
        if ($LASTEXITCODE -ne 0) {
            throw "gh secret set 失败（退出码 $LASTEXITCODE），Secret 未更新。"
        }
    }
    finally {
        if ($tmp) {
            try {
                if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
            }
            catch {
                Write-Warning "临时文件清理失败，请手动删除：$tmp"
            }
        }
    }
}

# ---------------------------------------------------------------- 自检

if ($SelfTest) {
    Write-Host ''
    Write-Host '== 脚本自检（不碰 keystore、不碰 GitHub） ==' -ForegroundColor Cyan
    $script:Pass = 0
    $script:Fail = 0
    function Assert-That {
        param([string] $Name, [bool] $Condition, [string] $Detail = '')
        if ($Condition) {
            $script:Pass++
            Write-Host ("  [PASS] {0} {1}" -f $Name, $Detail) -ForegroundColor Green
        }
        else {
            $script:Fail++
            Write-Host ("  [FAIL] {0} {1}" -f $Name, $Detail) -ForegroundColor Red
        }
    }

    $dir = Join-Path ([IO.Path]::GetTempPath()) ('mc-selftest-' + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $dir -Force)
    try {
        # 1. 正常文件：往返一致、单行、纯 Base64 字母表
        $src = Join-Path $dir 'sample.bin'
        $junk = New-Object byte[] 3602
        ([System.Security.Cryptography.RandomNumberGenerator]::Create()).GetBytes($junk)
        [IO.File]::WriteAllBytes($src, $junk)
        $r = ConvertTo-VerifiedBase64 -Path $src
        Assert-That '往返 SHA-256 一致' ($r.Sha256 -eq (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash.ToLowerInvariant())
        Assert-That 'Base64 是单行（无 CR/LF）' (-not ($r.Base64 -match "[\r\n]"))
        Assert-That 'Base64 只含字母表内字符' ($r.Base64 -match '^[A-Za-z0-9+/=]+$')
        Assert-That '字符数为 4 的倍数' (($r.Chars % 4) -eq 0) "($($r.Chars))"

        # 2. 过小的文件必须被拒
        $tiny = Join-Path $dir 'tiny.bin'
        [IO.File]::WriteAllBytes($tiny, (New-Object byte[] 10))
        $rejected = $false
        try { [void](ConvertTo-VerifiedBase64 -Path $tiny) } catch { $rejected = $true }
        Assert-That '过小文件被拒绝' $rejected

        # 3. 不存在的路径必须被拒
        $missing = $false
        try { [void](ConvertTo-VerifiedBase64 -Path (Join-Path $dir 'nope.bin')) } catch { $missing = $true }
        Assert-That '不存在的路径被拒绝' $missing

        # 4. 失败时：抛出来的必须是原始错误，而且临时文件要清干净
        $before = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'mc-ks-*.b64' -ErrorAction SilentlyContinue).Count
        $caught = $null
        try {
            Send-SecretToGitHub -Base64 $r.Base64 -Name 'SELFTEST' -Repo 'a/b' -GhCommand 'mc-command-that-does-not-exist'
        }
        catch {
            $caught = $_.Exception.Message
        }
        $after = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'mc-ks-*.b64' -ErrorAction SilentlyContinue).Count
        Assert-That '失败时抛出了异常' ($null -ne $caught)
        Assert-That '异常不是「$tmp 未设置」' ($caught -notmatch 'tmp|未设置|cannot be retrieved') "：$caught"
        Assert-That '失败后没有残留临时文件' ($after -le $before) "（前 $before / 后 $after）"
    }
    finally {
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
        $junk = $null
    }

    Write-Host ''
    Write-Host ("自检结果：{0} 通过 / {1} 失败" -f $script:Pass, $script:Fail) -ForegroundColor $(if ($script:Fail -eq 0) { 'Green' } else { 'Red' })
    return
}

# ---------------------------------------------------------------- 主流程

$info = ConvertTo-VerifiedBase64 -Path $KeystorePath

Write-Host ''
Write-Host "keystore : $KeystorePath"
Write-Host "大小     : $($info.Size) 字节"
Write-Host "SHA-256  : $($info.Sha256)"
Write-Host "Base64   : $($info.Chars) 字符（内容不显示）"
Write-Host ''

if ($DryRun) {
    Write-Host '已指定 -DryRun：只做读取与校验，没有写入任何 Secret。' -ForegroundColor Yellow
    $info = $null
    return
}

$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
if (-not $ghCmd) { throw '找不到 gh 命令，请先安装 GitHub CLI 并执行 gh auth login。' }

Send-SecretToGitHub -Base64 $info.Base64 -Name $SecretName -Repo $Repo -GhCommand $ghCmd.Source
$info = $null

Write-Host ''
Write-Host "已更新 Secret $SecretName（仓库 $Repo）。" -ForegroundColor Green
Write-Host '提醒：这次只换了 keystore 文件本身。如果你也换过口令，'
Write-Host '      ANDROID_KEYSTORE_PASSWORD 与 ANDROID_KEY_PASSWORD 必须一起更新，否则 CI 会打不开它。'
Write-Host '核对方式：gh secret list --repo ' + $Repo + '，看这个 Secret 的更新时间是不是刚刚。'
