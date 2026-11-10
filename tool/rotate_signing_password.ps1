#requires -Version 5.1
<#
.SYNOPSIS
    轮换主脑议会正式签名 keystore 的口令，证书与 keystore 本体保持不变。

.DESCRIPTION
    用途：正式签名口令疑似外泄，需要换口令但必须保留原证书（换证书会让所有已安装
    用户无法覆盖升级）。

    这个脚本只做三件事：加密备份 → 改口令 → 逐项验证。
    它不会、也不能：重新生成密钥、改证书、打印任何口令、把口令写进日志或命令行参数。

    口令输入方式：
      · 原口令由 keytool 自己在终端里询问（脚本不知道、不保存、不转述）。
      · 新口令由脚本用 Read-Host -AsSecureString 询问（终端不显示字符）。
      · 口令只经进程标准输入交给 keytool，不作为命令行参数出现，不进 PowerShell 历史。

.PARAMETER RunBuildCheck
    额外跑一次 `flutter build apk --release`，用新口令真实签一次包做端到端验证。
    产物落在 build/app/outputs/ 下，不碰项目根目录的历史 APK。

.PARAMETER RestoreFrom
    灾难恢复：用加密备份把 keystore 还原到轮换前的状态。

.PARAMETER SelfTest
    只测试加解密实现（用临时文件），不碰真实 keystore。

.EXAMPLE
    .\tool\rotate_signing_password.ps1

.EXAMPLE
    .\tool\rotate_signing_password.ps1 -RunBuildCheck

.EXAMPLE
    .\tool\rotate_signing_password.ps1 -RestoreFrom "D:\MindCouncil-Signing-Backup-20261110-210000-encrypted\mindcouncil-release.jks.mcks"
#>
[CmdletBinding()]
param(
    [string] $KeystorePath = 'C:\Users\Dr.FUT\MindCouncil-Signing\mindcouncil-release.jks',
    [string] $KeyPropertiesPath = 'C:\Users\Dr.FUT\MindCouncil-Signing\key.properties',
    [string] $PlaintextPasswordFile = 'C:\Users\Dr.FUT\MindCouncil-Signing\keystore-password.txt',
    [string] $Alias = 'mindcouncil',
    [string] $ExpectedKeystoreSha256 = '57b02aa363663b536477b86a612d9c5d6ecbdb6aeaf08b149005de1a2fd130c0',
    [string] $ExpectedCertSha256 = 'fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f',
    [string] $ApkPath = 'D:\workbuddy-homework\TXcloud-Jb\DEMO-1\mind_council\MindCouncil-v0.5.0.apk',
    [string] $RepoPath = 'D:\workbuddy-homework\TXcloud-Jb\DEMO-1\mind_council',
    [string] $BackupRoot = '',
    [string] $RestoreFrom = '',
    [switch] $RunBuildCheck,
    [switch] $SelfTest
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$script:Results = New-Object System.Collections.ArrayList
$BackupMagic = [Text.Encoding]::ASCII.GetBytes('MCKS1')
$Pbkdf2Iterations = 210000

# ================= 通用 =================

function Add-Result {
    param([string] $Item, [string] $Status, [string] $Detail)
    [void]$script:Results.Add([pscustomobject]@{ Item = $Item; Status = $Status; Detail = $Detail })
    $color = switch ($Status) {
        'PASS'    { 'Green' }
        'WARN'    { 'Yellow' }
        'BLOCKED' { 'Magenta' }
        default   { 'Red' }
    }
    Write-Host ("  [{0,-7}] {1} — {2}" -f $Status, $Item, $Detail) -ForegroundColor $color
}

function Write-Step {
    param([string] $Text)
    Write-Host ''
    Write-Host "== $Text ==" -ForegroundColor Cyan
}

function Get-FileSha256 {
    param([string] $Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Find-Tool {
    param([string] $Name, [string[]] $Candidates)
    foreach ($c in $Candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { return $c }
    }
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Read-SecretPlain {
    param([string] $Prompt)
    $secure = Read-Host -Prompt $Prompt -AsSecureString
    if ($null -eq $secure -or $secure.Length -eq 0) { throw '没有输入口令，已中止。' }
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

function ConvertTo-PropertiesValue {
    # java.util.Properties 用 ISO-8859-1 读文件：反斜杠要转义，非 ASCII 要写成 \uXXXX
    param([string] $Value)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $Value.ToCharArray()) {
        $code = [int]$ch
        if ($ch -eq '\') { [void]$sb.Append('\\') }
        elseif ($code -lt 32 -or $code -gt 126) { [void]$sb.Append(('\u{0:x4}' -f $code)) }
        else { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}

# ================= keytool =================

function Invoke-Keytool {
    <# 口令走标准输入，绝不放进命令行参数。返回 @{ ExitCode; StdOut; StdErr } #>
    param(
        [string] $Keytool,
        [string] $Arguments,
        [string[]] $StdinLines = @(),
        [int] $TimeoutSeconds = 90
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Keytool
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    foreach ($line in $StdinLines) { $proc.StandardInput.WriteLine($line) }
    $proc.StandardInput.Close()

    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
        try { $proc.Kill() } catch { }
        throw 'keytool 超时未返回，已中止。'
    }
    return @{ ExitCode = $proc.ExitCode; StdOut = $stdout; StdErr = $stderr }
}

function Get-CertFingerprintFromKeytool {
    param([string] $Keytool, [string] $Keystore, [string] $Alias, [string] $Password)
    $args = '-J-Dfile.encoding=UTF-8 -list -v -alias "{0}" -keystore "{1}"' -f $Alias, $Keystore
    $r = Invoke-Keytool -Keytool $Keytool -Arguments $args -StdinLines @($Password)
    $text = $r.StdOut + "`n" + $r.StdErr
    $m = [regex]::Match($text, 'SHA256:\s*([0-9A-Fa-f:]{95})')
    if (-not $m.Success) { return $null }
    return ($m.Groups[1].Value -replace ':', '').ToLowerInvariant()
}

function Test-PrivateKeyUsable {
    # -certreq 会真的用私钥签一份 CSR；能签出来就说明私钥确实被这个口令解开了。
    # 坑：keytool 输出的是 "-----BEGIN NEW CERTIFICATE REQUEST-----"，
    # 少一个 NEW 就会把"成功"误判成"失败"（这就是 2026-11-10 那次 FAIL 的原因）。
    param([string] $Keytool, [string] $Keystore, [string] $Alias, [string] $Password)
    $args = '-J-Dfile.encoding=UTF-8 -certreq -alias "{0}" -keystore "{1}"' -f $Alias, $Keystore
    $r = Invoke-Keytool -Keytool $Keytool -Arguments $args -StdinLines @($Password)
    if ($r.ExitCode -ne 0) { return $false }
    $text = $r.StdOut + "`n" + $r.StdErr
    return ($text -match 'BEGIN (NEW )?CERTIFICATE REQUEST')
}

# ================= 加密备份 =================

function Protect-File {
    param([string] $SourcePath, [string] $DestPath, [string] $Passphrase)
    $plain = [IO.File]::ReadAllBytes($SourcePath)
    $salt = New-Object byte[] 16
    $iv = New-Object byte[] 16
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($salt)
    $rng.GetBytes($iv)

    $kdf = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
        $Passphrase, $salt, $Pbkdf2Iterations,
        [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $material = $kdf.GetBytes(64)      # 前 32 字节 AES 密钥，后 32 字节 HMAC 密钥
    $kdf.Dispose()

    $aesKey = New-Object byte[] 32
    $macKey = New-Object byte[] 32
    [Array]::Copy($material, 0, $aesKey, 0, 32)
    [Array]::Copy($material, 32, $macKey, 0, 32)
    [Array]::Clear($material, 0, $material.Length)

    $aes = [System.Security.Cryptography.Aes]::Create()
    $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
    $aes.Key = $aesKey
    $aes.IV = $iv
    $enc = $aes.CreateEncryptor()
    $cipher = $enc.TransformFinalBlock($plain, 0, $plain.Length)
    $enc.Dispose()
    $aes.Dispose()

    # encrypt-then-MAC：MAC 覆盖 盐 || IV || 密文
    $toMac = New-Object byte[] (16 + 16 + $cipher.Length)
    [Array]::Copy($salt, 0, $toMac, 0, 16)
    [Array]::Copy($iv, 0, $toMac, 16, 16)
    [Array]::Copy($cipher, 0, $toMac, 32, $cipher.Length)
    $hmac = [System.Security.Cryptography.HMACSHA256]::new($macKey)
    $tag = $hmac.ComputeHash($toMac)
    $hmac.Dispose()

    $out = New-Object byte[] (4 + 16 + 16 + 32 + $cipher.Length)
    [Array]::Copy($BackupMagic, 0, $out, 0, 4)
    [Array]::Copy($salt, 0, $out, 4, 16)
    [Array]::Copy($iv, 0, $out, 20, 16)
    [Array]::Copy($tag, 0, $out, 36, 32)
    [Array]::Copy($cipher, 0, $out, 68, $cipher.Length)
    [IO.File]::WriteAllBytes($DestPath, $out)

    [Array]::Clear($aesKey, 0, $aesKey.Length)
    [Array]::Clear($macKey, 0, $macKey.Length)
    [Array]::Clear($plain, 0, $plain.Length)
    [Array]::Clear($toMac, 0, $toMac.Length)
}

function Unprotect-File {
    param([string] $SourcePath, [string] $DestPath, [string] $Passphrase)
    $raw = [IO.File]::ReadAllBytes($SourcePath)
    if ($raw.Length -lt 69) { throw '备份文件不完整。' }
    for ($i = 0; $i -lt 4; $i++) {
        if ($raw[$i] -ne $BackupMagic[$i]) { throw '不是本脚本生成的备份文件（魔数不符）。' }
    }
    $salt = New-Object byte[] 16; [Array]::Copy($raw, 4, $salt, 0, 16)
    $iv = New-Object byte[] 16; [Array]::Copy($raw, 20, $iv, 0, 16)
    $tag = New-Object byte[] 32; [Array]::Copy($raw, 36, $tag, 0, 32)
    $cipherLen = $raw.Length - 68
    $cipher = New-Object byte[] $cipherLen; [Array]::Copy($raw, 68, $cipher, 0, $cipherLen)

    $kdf = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
        $Passphrase, $salt, $Pbkdf2Iterations,
        [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $material = $kdf.GetBytes(64)
    $kdf.Dispose()
    $aesKey = New-Object byte[] 32
    $macKey = New-Object byte[] 32
    [Array]::Copy($material, 0, $aesKey, 0, 32)
    [Array]::Copy($material, 32, $macKey, 0, 32)
    [Array]::Clear($material, 0, $material.Length)

    $toMac = New-Object byte[] (32 + $cipherLen)
    [Array]::Copy($salt, 0, $toMac, 0, 16)
    [Array]::Copy($iv, 0, $toMac, 16, 16)
    [Array]::Copy($cipher, 0, $toMac, 32, $cipherLen)
    $hmac = [System.Security.Cryptography.HMACSHA256]::new($macKey)
    $calc = $hmac.ComputeHash($toMac)
    $hmac.Dispose()

    $diff = 0
    for ($i = 0; $i -lt 32; $i++) { if ($calc[$i] -ne $tag[$i]) { $diff++ } }
    if ($diff -ne 0) { throw '完整性校验失败：备份被改过，或口令不对。' }

    $aes = [System.Security.Cryptography.Aes]::Create()
    $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
    $aes.Key = $aesKey
    $aes.IV = $iv
    $dec = $aes.CreateDecryptor()
    $plain = $dec.TransformFinalBlock($cipher, 0, $cipher.Length)
    $dec.Dispose()
    $aes.Dispose()
    [IO.File]::WriteAllBytes($DestPath, $plain)

    [Array]::Clear($aesKey, 0, $aesKey.Length)
    [Array]::Clear($macKey, 0, $macKey.Length)
    [Array]::Clear($plain, 0, $plain.Length)
}

# ================= 自检（不碰真实 keystore） =================

if ($SelfTest) {
    Write-Step '自检：备份加解密'
    $tmpDir = Join-Path ([IO.Path]::GetTempPath()) ('mcks-selftest-' + [Guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $tmpDir -Force)
    try {
        $src = Join-Path $tmpDir 'plain.bin'
        $enc = Join-Path $tmpDir 'sealed.mcks'
        $dec = Join-Path $tmpDir 'restored.bin'
        $junk = New-Object byte[] (3602)
        ([System.Security.Cryptography.RandomNumberGenerator]::Create()).GetBytes($junk)
        [IO.File]::WriteAllBytes($src, $junk)
        [Array]::Clear($junk, 0, $junk.Length)

        $pw = [Guid]::NewGuid().ToString('N')   # 一次性测试口令，仅存在于内存
        Protect-File -SourcePath $src -DestPath $enc -Passphrase $pw
        Unprotect-File -SourcePath $enc -DestPath $dec -Passphrase $pw
        $h1 = Get-FileSha256 -Path $src
        $h2 = Get-FileSha256 -Path $dec
        if ($h1 -eq $h2) { Add-Result '往返一致' 'PASS' '3602 字节随机数据，解密后逐字节相同' }
        else { Add-Result '往返一致' 'FAIL' "$h1 vs $h2" }

        $wrongRejected = $false
        try { Unprotect-File -SourcePath $enc -DestPath $dec -Passphrase ($pw + 'x') } catch { $wrongRejected = $true }
        if ($wrongRejected) { Add-Result '错口令被拒绝' 'PASS' 'HMAC 校验拦住了' }
        else { Add-Result '错口令被拒绝' 'FAIL' '错口令居然解开了' }

        $bytes = [IO.File]::ReadAllBytes($enc)
        $bytes[$bytes.Length - 1] = $bytes[$bytes.Length - 1] -bxor 0xFF
        [IO.File]::WriteAllBytes($enc, $bytes)
        $tamperRejected = $false
        try { Unprotect-File -SourcePath $enc -DestPath $dec -Passphrase $pw } catch { $tamperRejected = $true }
        if ($tamperRejected) { Add-Result '篡改被拒绝' 'PASS' '改一个字节就解不开' }
        else { Add-Result '篡改被拒绝' 'FAIL' '篡改后仍然解开' }

        $escaped = ConvertTo-PropertiesValue 'a\b c中'
        if ($escaped -eq 'a\\b c\u4e2d') { Add-Result 'properties 转义' 'PASS' '反斜杠与非 ASCII 均正确转义' }
        else { Add-Result 'properties 转义' 'FAIL' $escaped }
    }
    finally {
        Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host ''
    $failCount = @($script:Results | Where-Object { $_.Status -eq 'FAIL' }).Count
    if ($failCount -eq 0) { Write-Host '自检全部通过。' -ForegroundColor Green } else { Write-Host '自检有失败项。' -ForegroundColor Red }
    return
}

# ================= 0. 环境检查 =================

Write-Step '0. 环境检查'

$keytool = Find-Tool -Name 'keytool' -Candidates @(
    'D:\jdk\bin\keytool.exe',
    (Join-Path $env:JAVA_HOME 'bin\keytool.exe')
)
if (-not $keytool) { throw '找不到 keytool。请确认 D:\jdk\bin\keytool.exe 存在，或设置 JAVA_HOME。' }
Add-Result 'keytool 可用' 'PASS' $keytool

$apksigner = Find-Tool -Name 'apksigner.bat' -Candidates @(
    'D:\dev\android-sdk\build-tools\36.0.0\apksigner.bat'
)
if (-not $apksigner) { Add-Result 'apksigner 可用' 'WARN' '未找到，稍后跳过 APK 签名核验' }
else { Add-Result 'apksigner 可用' 'PASS' $apksigner }

if (-not (Test-Path -LiteralPath $KeystorePath)) {
    Add-Result '原始 keystore 存在' 'BLOCKED' "找不到 $KeystorePath"
    throw "找不到 keystore：$KeystorePath"
}
Add-Result '原始 keystore 存在' 'PASS' ("{0}（{1} 字节）" -f $KeystorePath, (Get-Item -LiteralPath $KeystorePath).Length)

# ================= 恢复模式 =================

if ($RestoreFrom) {
    Write-Step 'R. 从加密备份恢复'
    if (-not (Test-Path -LiteralPath $RestoreFrom)) { throw "找不到备份文件：$RestoreFrom" }
    $pw = Read-SecretPlain '输入该备份的加密口令（输入时不显示）'
    $tmp = [IO.Path]::GetTempFileName()
    try {
        Unprotect-File -SourcePath $RestoreFrom -DestPath $tmp -Passphrase $pw
        $restoredHash = Get-FileSha256 -Path $tmp
        Copy-Item -LiteralPath $tmp -Destination $KeystorePath -Force
        Add-Result '恢复后的 keystore SHA-256' 'PASS' $restoredHash
        $metaPath = "$RestoreFrom.meta.json"
        if (Test-Path -LiteralPath $metaPath) {
            $meta = Get-Content -LiteralPath $metaPath -Raw | ConvertFrom-Json
            if ($meta.originalSha256 -eq $restoredHash) {
                Add-Result '与备份记录一致' 'PASS' '逐字节回到了轮换前'
            }
            else {
                Add-Result '与备份记录一致' 'FAIL' "备份记录为 $($meta.originalSha256)"
            }
        }
    }
    finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
        $pw = $null
    }
    Write-Host ''
    Write-Host '恢复完成：keystore 用的是轮换之前那份口令。' -ForegroundColor Yellow
    return
}

# ================= A. 加密备份 =================

Write-Step 'A. 加密备份'

$hashBefore = Get-FileSha256 -Path $KeystorePath
Add-Result '轮换前 SHA-256' 'PASS' $hashBefore
if ($hashBefore -eq $ExpectedKeystoreSha256) {
    Add-Result '与已知基线一致' 'PASS' 'keystore 没有被改动过'
}
else {
    Add-Result '与已知基线一致' 'WARN' "基线为 $ExpectedKeystoreSha256，请先确认这个文件确实是正式 keystore"
}

if (-not $BackupRoot) {
    $BackupRoot = Join-Path 'D:\' ('MindCouncil-Signing-Backup-{0}-encrypted' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
}
if (-not (Test-Path -LiteralPath $BackupRoot)) {
    [void](New-Item -ItemType Directory -Path $BackupRoot -Force)
}
& icacls $BackupRoot /inheritance:r /grant:r "$($env:USERNAME):(OI)(CI)F" *> $null
if ($LASTEXITCODE -eq 0) { Add-Result '备份目录权限' 'PASS' '已移除继承，仅当前用户可访问' }
else { Add-Result '备份目录权限' 'WARN' 'icacls 未成功，请手动确认目录权限' }

Write-Host '这一步给「轮换前」的 keystore 做一份加密副本，放在 D: 盘（与 keystore 不同盘）。' -ForegroundColor DarkGray
Write-Host '备份口令请单独设一个，并存进密码管理器——它是恢复时的唯一凭据。' -ForegroundColor DarkGray
$backupPw1 = Read-SecretPlain '备份加密口令（至少 12 位，建议一整句话）'
$backupPw2 = Read-SecretPlain '再输一次备份加密口令'
if ($backupPw1 -ne $backupPw2) {
    $backupPw1 = $null; $backupPw2 = $null
    Add-Result '备份口令两次一致' 'FAIL' '两次输入不同，已中止（没有改动任何文件）'
    throw '两次输入的备份口令不一致。'
}
if ($backupPw1.Length -lt 12) { Add-Result '备份口令强度' 'WARN' '少于 12 位' }
else { Add-Result '备份口令强度' 'PASS' '不少于 12 位' }

$backupFile = Join-Path $BackupRoot ((Split-Path -Leaf $KeystorePath) + '.mcks')
Protect-File -SourcePath $KeystorePath -DestPath $backupFile -Passphrase $backupPw1
Add-Result '生成加密备份' 'PASS' $backupFile

$verifyTmp = [IO.Path]::GetTempFileName()
try {
    Unprotect-File -SourcePath $backupFile -DestPath $verifyTmp -Passphrase $backupPw1
    $roundTripHash = Get-FileSha256 -Path $verifyTmp
    if ($roundTripHash -eq $hashBefore) {
        Add-Result '备份回读哈希一致' 'PASS' '解密后与原始文件逐字节一致'
    }
    else {
        Add-Result '备份回读哈希一致' 'FAIL' "回读得到 $roundTripHash"
        throw '备份回读校验失败，已中止（没有改动 keystore）。'
    }
}
finally {
    if (Test-Path -LiteralPath $verifyTmp) { Remove-Item -LiteralPath $verifyTmp -Force }
    $backupPw1 = $null
    $backupPw2 = $null
}

$meta = [ordered]@{
    purpose        = 'mindcouncil release keystore 口令轮换前的加密备份'
    createdAt      = (Get-Date).ToString('o')
    alias          = $Alias
    originalSha256 = $hashBefore
    certSha256     = $ExpectedCertSha256
    algorithm      = 'PBKDF2-HMAC-SHA256(210000) + AES-256-CBC + HMAC-SHA256'
    restoreCommand = "powershell -ExecutionPolicy Bypass -File tool\rotate_signing_password.ps1 -RestoreFrom `"$backupFile`""
}
$meta | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath "$backupFile.meta.json" -Encoding UTF8
Add-Result '备份元信息' 'PASS' '同目录 .meta.json（不含口令）'

# ================= B. 口令轮换 =================

Write-Step 'B. 口令轮换'

Write-Host '接下来由 keytool 自己在终端里询问口令：' -ForegroundColor DarkGray
Write-Host '  先输「当前口令」，再连输两次「新口令」。输入时屏幕上不会有任何字符。' -ForegroundColor DarkGray
Write-Host ''
& $keytool -storepasswd -keystore $KeystorePath
if ($LASTEXITCODE -ne 0) {
    Add-Result '修改 keystore 口令' 'FAIL' "keytool 返回 $LASTEXITCODE，keystore 未改动"
    throw 'keytool 修改口令失败。可用 A 步的加密备份恢复（-RestoreFrom），再排查。'
}
Add-Result '修改 keystore 口令' 'PASS' 'keytool -storepasswd 已成功'

$hashAfter = Get-FileSha256 -Path $KeystorePath
Add-Result '轮换后 SHA-256' 'PASS' $hashAfter
Add-Result '文件已被重写' 'PASS' '口令变了所以字节变了；证书是否不变，下面逐项验证'

$storeType = 'PKCS12'
$head = [IO.File]::ReadAllBytes($KeystorePath)
if ($head.Length -ge 2 -and -not ($head[0] -eq 0x30 -and $head[1] -eq 0x82)) { $storeType = 'JKS' }
if ($storeType -eq 'PKCS12') {
    Add-Result '私钥口令独立设置' 'BLOCKED' 'JDK 在 PKCS12 下不支持 -keypasswd（会抛 UnsupportedOperationException），私钥与 keystore 共用同一口令。这是格式限制，不是我省略了这一步'
}
else {
    Write-Host '当前是 JKS 格式，可以为私钥单独设一个口令。' -ForegroundColor DarkGray
    & $keytool -keypasswd -alias $Alias -keystore $KeystorePath
    if ($LASTEXITCODE -eq 0) { Add-Result '私钥口令独立设置' 'PASS' '已与 keystore 口令不同' }
    else { Add-Result '私钥口令独立设置' 'FAIL' "keytool 返回 $LASTEXITCODE" }
}

# ================= C. 验证（先验再写配置） =================

Write-Step 'C. 验证'

$newPw = $null
try {
    Write-Host '请再输一次新口令：先验证它真能打开 keystore，再写进本地签名配置。' -ForegroundColor DarkGray
    $newPw = Read-SecretPlain '新 keystore 口令'

    $fp = Get-CertFingerprintFromKeytool -Keytool $keytool -Keystore $KeystorePath -Alias $Alias -Password $newPw
    if (-not $fp) {
        Add-Result '新口令能打开 keystore' 'FAIL' '读不到证书信息（口令可能输错）；没有改动 key.properties'
        throw '新口令无法打开 keystore。'
    }
    Add-Result '新口令能打开 keystore' 'PASS' 'keytool -list -v 成功'
    Add-Result '别名仍存在' 'PASS' $Alias

    if ($fp -eq $ExpectedCertSha256) {
        Add-Result '证书指纹与轮换前一致' 'PASS' $fp
    }
    else {
        Add-Result '证书指纹与轮换前一致' 'FAIL' "得到 $fp，期望 $ExpectedCertSha256"
    }

    if (Test-PrivateKeyUsable -Keytool $keytool -Keystore $KeystorePath -Alias $Alias -Password $newPw) {
        Add-Result '私钥可用新口令解密' 'PASS' 'certreq 真的签出了 CSR，私钥解开了'
    }
    else {
        Add-Result '私钥可用新口令解密' 'FAIL' 'certreq 失败'
    }

    # 验证通过才写配置，避免把错口令写进去
    if (Test-Path -LiteralPath $KeyPropertiesPath) {
        $lines = [IO.File]::ReadAllLines($KeyPropertiesPath)
        $escaped = ConvertTo-PropertiesValue $newPw
        $changed = 0
        for ($i = 0; $i -lt $lines.Length; $i++) {
            if ($lines[$i] -match '^\s*storePassword\s*=') { $lines[$i] = 'storePassword=' + $escaped; $changed++ }
            elseif ($lines[$i] -match '^\s*keyPassword\s*=') { $lines[$i] = 'keyPassword=' + $escaped; $changed++ }
        }
        if ($changed -ge 2) {
            [IO.File]::WriteAllLines($KeyPropertiesPath, $lines)
            Add-Result '更新 key.properties' 'PASS' "已替换 $changed 行口令字段（内容未回显）"
        }
        else {
            Add-Result '更新 key.properties' 'FAIL' '没找到 storePassword / keyPassword 两行，未修改'
        }
        $lines = $null
        $escaped = $null
    }
    else {
        Add-Result '更新 key.properties' 'BLOCKED' "找不到 $KeyPropertiesPath"
    }
}
finally {
    $newPw = $null
}

if ($apksigner -and (Test-Path -LiteralPath $ApkPath)) {
    # 不能用 `& apksigner ... 2>&1 | Out-String`：PowerShell 5.1 会把原生程序的 stderr
    # 当成 ErrorRecord，在 $ErrorActionPreference='Stop' 下直接抛 NativeCommandError。
    # JDK 24+ 的 apksigner 每次都会往 stderr 打 JEP 472 的 native-access 警告，
    # 于是"验证成功"会被这句无害警告盖成"脚本崩了"——2026-11-10 那次就是这样。
    # 正确做法：只在这次调用期间把 ErrorActionPreference 放成 Continue，把两股分开收，
    # 结论只看 $LASTEXITCODE 与 stdout 里的指纹，stderr 只作为参考信息记录条数。
    $prevEap = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $merged = & $apksigner verify --print-certs $ApkPath 2>&1
        $apkCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $prevEap
    }
    $apkErr = @($merged | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
    $apkText = (@($merged | ForEach-Object { $_.ToString() }) -join "`n")

    if ($apkCode -ne 0) {
        $firstErr = '（stderr 为空）'
        if ($apkErr.Count -gt 0) { $firstErr = $apkErr[0].ToString() }
        Add-Result 'v0.5.0 APK 签名核验' 'FAIL' "apksigner 退出码 $apkCode：$firstErr"
    }
    else {
        $m = [regex]::Match($apkText, 'certificate SHA-256 digest:\s*([0-9a-fA-F]{64})')
        if ($m.Success) {
            $apkFp = $m.Groups[1].Value.ToLowerInvariant()
            $note = "退出码 0；stderr $($apkErr.Count) 行 Java 警告（不影响结论）"
            if ($apkFp -eq $ExpectedCertSha256) { Add-Result 'v0.5.0 APK 签名身份' 'PASS' "$apkFp（$note）" }
            else { Add-Result 'v0.5.0 APK 签名身份' 'FAIL' "得到 $apkFp，期望 $ExpectedCertSha256" }
        }
        else {
            Add-Result 'v0.5.0 APK 签名身份' 'WARN' '退出码 0，但没从 stdout 解析出证书指纹'
        }
    }
}
else {
    Add-Result 'v0.5.0 APK 签名身份' 'WARN' 'APK 不存在，跳过'
}

$gitExe = Find-Tool -Name 'git' -Candidates @(
    'C:\Program Files\Git\cmd\git.exe',
    'C:\Users\Dr.FUT\.workbuddy\binaries\PortableGit\versions\1.3.0\cmd\git.exe'
)
if (-not $gitExe) {
    Add-Result 'Git 未跟踪签名配置/密钥' 'WARN' 'PATH 里没有 git，跳过；可手动跑 git ls-files 检查'
}
elseif (-not (Test-Path -LiteralPath (Join-Path $RepoPath '.git'))) {
    Add-Result 'Git 未跟踪签名配置/密钥' 'WARN' '找不到 .git 目录'
}
else {
    try {
        $tracked = @(& $gitExe -C $RepoPath ls-files)
        $leaks = @($tracked | Where-Object { $_ -match '(?i)(key\.properties|\.jks$|\.keystore$|\.p12$|keystore-password)' })
        if ($leaks.Count -eq 0) {
            Add-Result 'Git 未跟踪签名配置/密钥' 'PASS' "扫描 $($tracked.Count) 个被跟踪文件，命中 0 个"
        }
        else {
            Add-Result 'Git 未跟踪签名配置/密钥' 'FAIL' ($leaks -join ', ')
        }
    }
    catch {
        Add-Result 'Git 未跟踪签名配置/密钥' 'WARN' "git 执行失败：$($_.Exception.Message)"
    }
}

# ================= 可选：端到端签一次包 =================

if ($RunBuildCheck) {
    Write-Step 'C+. 端到端：用新口令真签一次包'
    Push-Location $RepoPath
    try {
        $env:MINDCOUNCIL_KEY_PROPERTIES = $KeyPropertiesPath
        $flutter = 'D:\dev\flutter\bin\flutter.bat'
        if (-not (Test-Path -LiteralPath $flutter)) {
            $cmd = Get-Command flutter -ErrorAction SilentlyContinue
            if ($cmd) { $flutter = $cmd.Source }
        }
        if ($flutter) {
            # 同样不能用 `& flutter ... 2>&1 | ...`：flutter/gradle 往 stderr 打的东西很多，
            # 在 Stop 下会变成 NativeCommandError 把构建结果盖掉。
            $prevEapBuild = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $buildLog = & $flutter build apk --release 2>&1
                $buildCode = $LASTEXITCODE
            }
            finally {
                $ErrorActionPreference = $prevEapBuild
            }
            @($buildLog | Select-Object -Last 6) | ForEach-Object { $_.ToString() } | Write-Host
            if ($buildCode -ne 0) {
                Add-Result '用新口令签名构建' 'FAIL' "退出码 $buildCode，多半是 key.properties 与 keystore 口令不一致"
            }
            else {
                Add-Result '用新口令签名构建' 'PASS' 'flutter build apk --release 成功'
                # 真的拿新产物验一遍签名：这是唯一能证明"私钥确实能用新口令解开"的端到端证据
                $freshApk = Join-Path $RepoPath 'build\app\outputs\flutter-apk\app-release.apk'
                if ((Test-Path -LiteralPath $freshApk) -and $apksigner) {
                    $prevEapApk = $ErrorActionPreference
                    try {
                        $ErrorActionPreference = 'Continue'
                        $freshOut = & $apksigner verify --print-certs $freshApk 2>&1
                        $freshCode = $LASTEXITCODE
                    }
                    finally {
                        $ErrorActionPreference = $prevEapApk
                    }
                    $freshText = (@($freshOut | ForEach-Object { $_.ToString() }) -join "`n")
                    $freshMatch = [regex]::Match($freshText, 'certificate SHA-256 digest:\s*([0-9a-fA-F]{64})')
                    if ($freshCode -eq 0 -and $freshMatch.Success) {
                        $freshFp = $freshMatch.Groups[1].Value.ToLowerInvariant()
                        if ($freshFp -eq $ExpectedCertSha256) {
                            Add-Result '新构建产物签名身份' 'PASS' "$freshFp — 真拿新口令签出来的包，证书没变"
                        }
                        else {
                            Add-Result '新构建产物签名身份' 'FAIL' "得到 $freshFp，期望 $ExpectedCertSha256"
                        }
                    }
                    else {
                        Add-Result '新构建产物签名身份' 'WARN' "apksigner 退出码 $freshCode，没解析出证书"
                    }
                }
                else {
                    Add-Result '新构建产物签名身份' 'WARN' '找不到构建产物或 apksigner，跳过'
                }
            }
        }
        else {
            Add-Result '用新口令签名构建' 'WARN' '找不到 flutter 命令，跳过'
        }
    }
    finally {
        Pop-Location
    }
}

# ================= D. 明文口令文件 =================

Write-Step 'D. 明文口令文件'

if (Test-Path -LiteralPath $PlaintextPasswordFile) {
    Write-Host '检测到明文口令文件：' -NoNewline
    Write-Host $PlaintextPasswordFile -ForegroundColor Yellow
    $answer = Read-Host '新口令已存进密码管理器了吗？确认后我会随机覆写并删除它 (y/N)'
    if ($answer -match '^(y|Y|yes|YES)$') {
        try {
            $len = (Get-Item -LiteralPath $PlaintextPasswordFile).Length
            $junk = New-Object byte[] $len
            ([System.Security.Cryptography.RandomNumberGenerator]::Create()).GetBytes($junk)
            [IO.File]::WriteAllBytes($PlaintextPasswordFile, $junk)
            [Array]::Clear($junk, 0, $junk.Length)
            Remove-Item -LiteralPath $PlaintextPasswordFile -Force
            Add-Result '清理明文口令文件' 'PASS' '已随机覆写后删除（旧口令随之作废）'
        }
        catch {
            Add-Result '清理明文口令文件' 'WARN' '删除失败，请手动删除'
        }
    }
    else {
        Add-Result '清理明文口令文件' 'WARN' '已跳过；旧口令已作废，建议尽快删掉'
    }
}
else {
    Add-Result '清理明文口令文件' 'PASS' '不存在明文口令文件'
}

# ================= 汇总 =================

Write-Step '汇总'
Write-Host ''
$script:Results | Format-Table -AutoSize -Wrap | Out-String | Write-Host

$failCount = @($script:Results | Where-Object { $_.Status -eq 'FAIL' }).Count
$blockedCount = @($script:Results | Where-Object { $_.Status -eq 'BLOCKED' }).Count

Write-Host ''
if ($failCount -eq 0) {
    Write-Host '口令轮换完成，证书身份未变。' -ForegroundColor Green
}
else {
    Write-Host "有 $failCount 项失败，请先处理再继续。" -ForegroundColor Red
}
if ($blockedCount -gt 0) {
    Write-Host "有 $blockedCount 项 BLOCKED，含义见上表。" -ForegroundColor Magenta
}

Write-Host ''
Write-Host '仍需你手动完成：' -ForegroundColor Cyan
Write-Host '  1. 新口令存进密码管理器（脚本从不保存、从不打印）。'
Write-Host '  2. GitHub → Settings → Secrets and variables → Actions，更新两个 Secret：'
Write-Host '       ANDROID_KEYSTORE_PASSWORD'
Write-Host '       ANDROID_KEY_PASSWORD'
Write-Host '     PKCS12 下两者相同。我读不到 Secret，也不需要你告诉我。'
Write-Host '  3. 轮换前的加密备份留一份在异地。旧明文副本（backup-20261110、'
Write-Host '     D:\MindCouncil-Signing-Backup-*）仍用已作废的旧口令，建议一并加密或销毁。'
Write-Host ''
Write-Host '本次输出中不含任何口令。' -ForegroundColor DarkGray
