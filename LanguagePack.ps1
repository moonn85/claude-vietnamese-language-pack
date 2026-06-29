[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$Extract,
    [switch]$NoRestart,
    [switch]$PauseAtEnd
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$locale = "vi-VN"
$fallbackLocale = "en-US"
$packDir = Join-Path $scriptDir "translated-vi-VN"
$backupDir = Join-Path ([System.IO.Path]::GetTempPath()) "claude-vi-vn-backup"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Ensure-Administrator {
    param(
        [string[]]$Arguments = @()
    )

    if (Test-IsAdministrator) {
        return
    }

    $argumentList = @(
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        "`"$PSCommandPath`""
    ) + $Arguments

    Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argumentList | Out-Null
    exit
}

function Wait-BeforeExit {
    if (-not $PauseAtEnd) {
        return
    }

    Write-Host ""
    [void](Read-Host "Nhấn Enter để đóng cửa sổ")
}

function Write-Utf8File {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )

    $parent = Split-Path -Parent $Path
    if ($parent) {
        [System.IO.Directory]::CreateDirectory($parent) | Out-Null
    }

    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Find-ClaudePath {
    try {
        $pkg = Get-AppxPackage -Name Claude -ErrorAction Stop |
            Sort-Object Version -Descending |
            Select-Object -First 1
        if ($pkg -and $pkg.InstallLocation -and (Test-Path -LiteralPath $pkg.InstallLocation)) {
            return $pkg.InstallLocation
        }
    }
    catch {
    }

    try {
        $deployments = Get-ChildItem "HKLM:\Software\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Deployments" -ErrorAction Stop |
            Where-Object { $_.PSChildName -like "Claude*" } |
            Sort-Object PSChildName -Descending

        foreach ($deployment in $deployments) {
            $candidate = Join-Path ${env:ProgramFiles} "WindowsApps\$($deployment.PSChildName)"
            if (Test-Path -LiteralPath $candidate) {
                return $candidate
            }
        }
    }
    catch {
    }

    $windowsApps = Join-Path ${env:ProgramFiles} "WindowsApps"
    if (Test-Path -LiteralPath $windowsApps) {
        $candidate = Get-ChildItem -LiteralPath $windowsApps -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like "Claude*" } |
            Sort-Object Name -Descending |
            Select-Object -First 1

        if ($candidate) {
            return $candidate.FullName
        }
    }

    return $null
}

function Get-ResourcesPath {
    param(
        [Parameter(Mandatory = $true)][string]$ClaudePath
    )

    $resourcesPath = Join-Path $ClaudePath "app\resources"
    if (Test-Path -LiteralPath $resourcesPath) {
        return $resourcesPath
    }

    return $null
}

function Grant-WriteAccess {
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    try {
        $item = Get-Item -LiteralPath $Path -ErrorAction Stop
        $takeownArgs = @("/f", $Path, "/a")
        if ($item.PSIsContainer) {
            $takeownArgs += @("/r", "/d", "Y")
        }

        & takeown.exe @takeownArgs | Out-Null

        $identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        if ($identity) {
            & icacls.exe $Path "/grant" "${identity}:(F)" "/t" "/c" | Out-Null
        }
    }
    catch {
    }
}

function Backup-File {
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return
    }

    [System.IO.Directory]::CreateDirectory($backupDir) | Out-Null
    Copy-Item -LiteralPath $Path -Destination (Join-Path $backupDir (Split-Path $Path -Leaf)) -Force
}

function Patch-JsLanguage {
    param(
        [Parameter(Mandatory = $true)][string]$ResourcesPath
    )

    $assetsDir = Join-Path $ResourcesPath "ion-dist\assets\v1"
    if (-not (Test-Path -LiteralPath $assetsDir -PathType Container)) {
        Write-Host "  [Cảnh báo] Không tìm thấy thư mục assets, bỏ qua vá JS" -ForegroundColor Yellow
        return $false
    }

    $jsFiles = Get-ChildItem -LiteralPath $assetsDir -Filter "*.js" -File -ErrorAction SilentlyContinue
    if (-not $jsFiles) {
        Write-Host "  [Cảnh báo] Không tìm thấy file JS frontend, bỏ qua vá JS" -ForegroundColor Yellow
        return $false
    }

    $exactOld = 'Mz=["en-US","de-DE","fr-FR","ko-KR","ja-JP","es-419","es-ES","it-IT","hi-IN","pt-BR","id-ID"]'
    $exactNew = 'Mz=["en-US","de-DE","fr-FR","ko-KR","ja-JP","es-419","es-ES","it-IT","hi-IN","pt-BR","id-ID","vi-VN"]'
    $regex = [regex]'((?:\w+)=\["en-US"(?:,"[^"]+")+)\]'

    $patched = $false

    foreach ($jsFile in $jsFiles) {
        Grant-WriteAccess -Path $jsFile.FullName

        $content = [System.IO.File]::ReadAllText($jsFile.FullName)
        if ($content.Contains('"vi-VN"')) {
            Write-Host "  Đã đăng ký: $($jsFile.Name)"
            $patched = $true
            continue
        }

        Backup-File -Path $jsFile.FullName

        if ($content.Contains($exactOld)) {
            $newContent = $content.Replace($exactOld, $exactNew)
            Write-Utf8File -Path $jsFile.FullName -Content $newContent
            Write-Host "  Đã áp dụng vá JS: $($jsFile.Name)"
            $patched = $true
            continue
        }

        $newContent = $regex.Replace($content, '$1,"vi-VN"]', 1)
        if ($newContent -ne $content) {
            Write-Utf8File -Path $jsFile.FullName -Content $newContent
            Write-Host "  Đã áp dụng vá JS bằng regex: $($jsFile.Name)"
            $patched = $true
            continue
        }

        Write-Host "  [Cảnh báo] Không khớp danh sách ngôn ngữ: $($jsFile.Name) (Claude có thể đã cập nhật)" -ForegroundColor Yellow
    }

    return $patched
}

function Unpatch-JsLanguage {
    param(
        [Parameter(Mandatory = $true)][string]$ResourcesPath
    )

    $assetsDir = Join-Path $ResourcesPath "ion-dist\assets\v1"
    if (-not (Test-Path -LiteralPath $assetsDir -PathType Container)) {
        Write-Host "  [Cảnh báo] Không tìm thấy thư mục assets" -ForegroundColor Yellow
        return
    }

    $jsFiles = Get-ChildItem -LiteralPath $assetsDir -Filter "*.js" -File -ErrorAction SilentlyContinue
    $exactOld = 'Mz=["en-US","de-DE","fr-FR","ko-KR","ja-JP","es-419","es-ES","it-IT","hi-IN","pt-BR","id-ID","vi-VN"]'
    $exactNew = 'Mz=["en-US","de-DE","fr-FR","ko-KR","ja-JP","es-419","es-ES","it-IT","hi-IN","pt-BR","id-ID"]'
    $regex = [regex]'((?:\w+)=\[(?:"[^"]+",)+)"vi-VN"\]'

    foreach ($jsFile in $jsFiles) {
        $backupPath = Join-Path $backupDir $jsFile.Name

        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            Grant-WriteAccess -Path $jsFile.FullName
            Copy-Item -LiteralPath $backupPath -Destination $jsFile.FullName -Force
            Write-Host "  Đã khôi phục từ bản sao lưu: $($jsFile.Name)"
            continue
        }

        Grant-WriteAccess -Path $jsFile.FullName
        $content = [System.IO.File]::ReadAllText($jsFile.FullName)

        if (-not $content.Contains('"vi-VN"')) {
            Write-Host "  Không cần khôi phục: $($jsFile.Name)"
            continue
        }

        if ($content.Contains($exactOld)) {
            $newContent = $content.Replace($exactOld, $exactNew)
            Write-Utf8File -Path $jsFile.FullName -Content $newContent
            Write-Host "  Đã khôi phục đăng ký ngôn ngữ: $($jsFile.Name)"
            continue
        }

        $newContent = $regex.Replace($content, '$1]', 1)
        if ($newContent -ne $content) {
            Write-Utf8File -Path $jsFile.FullName -Content $newContent
            Write-Host "  Đã khôi phục đăng ký ngôn ngữ bằng regex: $($jsFile.Name)"
            continue
        }

        Write-Host "  [Cảnh báo] Không thể gỡ vi-VN: $($jsFile.Name)" -ForegroundColor Yellow
        Write-Host "  Nên cài lại Claude Desktop nếu giao diện không trở về mặc định" -ForegroundColor Yellow
    }

    if (Test-Path -LiteralPath $backupDir -PathType Container) {
        Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "  Đã dọn bản sao lưu"
    }
}

function Update-Config {
    param(
        [Parameter(Mandatory = $true)][string]$Locale
    )

    $base = Join-Path ${env:LOCALAPPDATA} "Packages\Claude_pzs8sxrjxfjjc"
    $configPaths = @(
        (Join-Path $base "LocalCache\Roaming\Claude\config.json"),
        (Join-Path $base "LocalCache\Roaming\Claude-3p\config.json")
    )

    foreach ($configPath in $configPaths) {
        if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
            continue
        }

        try {
            $raw = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8
            $config = $raw | ConvertFrom-Json

            if ($config.PSObject.Properties.Name -contains "locale") {
                $config.locale = $Locale
            }
            else {
                $config | Add-Member -NotePropertyName "locale" -NotePropertyValue $Locale
            }

            $json = $config | ConvertTo-Json -Depth 100
            Write-Utf8File -Path $configPath -Content $json
            Write-Host "  $(Split-Path $configPath -Leaf)"
        }
        catch {
            Write-Host "  [Cảnh báo] Cập nhật cấu hình thất bại: $(Split-Path $configPath -Leaf) ($($_.Exception.Message))" -ForegroundColor Yellow
        }
    }
}

function Get-ClaudeApplicationId {
    param(
        [Parameter(Mandatory = $true)][string]$ClaudePath
    )

    $manifestPath = Join-Path $ClaudePath "AppxManifest.xml"
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        return $null
    }

    try {
        [xml]$manifest = Get-Content -LiteralPath $manifestPath -Raw
        $application = @($manifest.Package.Applications.Application | Select-Object -First 1)[0]
        if ($application -and $application.Id) {
            return [string]$application.Id
        }
    }
    catch {
    }

    return $null
}

function Get-ClaudePackageFamilyName {
    param(
        [Parameter(Mandatory = $true)][string]$ClaudePath
    )

    try {
        $resolvedClaudePath = [System.IO.Path]::GetFullPath($ClaudePath).TrimEnd("\")
        $pkg = Get-AppxPackage -Name Claude -ErrorAction Stop |
            Sort-Object Version -Descending |
            Where-Object {
                $_.InstallLocation -and
                ([System.IO.Path]::GetFullPath($_.InstallLocation).TrimEnd("\") -ieq $resolvedClaudePath)
            } |
            Select-Object -First 1

        if ($pkg -and $pkg.PackageFamilyName) {
            return [string]$pkg.PackageFamilyName
        }
    }
    catch {
    }

    try {
        [xml]$manifest = Get-Content -LiteralPath (Join-Path $ClaudePath "AppxManifest.xml") -Raw
        $identityName = [string]$manifest.Package.Identity.Name
        $folderName = Split-Path -Leaf $ClaudePath
        if ($identityName -and ($folderName -match "__([^_\\]+)$")) {
            return "$identityName`_$($Matches[1])"
        }
    }
    catch {
    }

    return $null
}

function Get-ClaudeAppUserModelId {
    param(
        [Parameter(Mandatory = $true)][string]$ClaudePath
    )

    $packageFamilyName = Get-ClaudePackageFamilyName -ClaudePath $ClaudePath
    $applicationId = Get-ClaudeApplicationId -ClaudePath $ClaudePath

    if ($packageFamilyName -and $applicationId) {
        return "$packageFamilyName!$applicationId"
    }

    return $null
}

function Start-ClaudeWithExplorer {
    param(
        [Parameter(Mandatory = $true)][string]$Target
    )

    try {
        $argument = $Target
        if ($Target -notlike "shell:*") {
            $argument = "`"$Target`""
        }

        Start-Process -FilePath "explorer.exe" -ArgumentList $argument | Out-Null
        return $true
    }
    catch {
        return $false
    }
}

function Start-ClaudeWithWmi {
    param(
        [Parameter(Mandatory = $true)][string]$ExePath
    )

    try {
        $workingDirectory = Split-Path -Parent $ExePath
        $result = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
            CommandLine      = "`"$ExePath`""
            CurrentDirectory = $workingDirectory
        }

        return ($result.ReturnValue -eq 0)
    }
    catch {
        return $false
    }
}

function Start-ClaudeDetached {
    param(
        [Parameter(Mandatory = $true)][string]$ClaudePath
    )

    $appUserModelId = Get-ClaudeAppUserModelId -ClaudePath $ClaudePath
    if ($appUserModelId) {
        if (Start-ClaudeWithExplorer -Target "shell:AppsFolder\$appUserModelId") {
            return $true
        }
    }

    $exe = Join-Path $ClaudePath "app\claude.exe"
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        return $false
    }

    if (Start-ClaudeWithExplorer -Target $exe) {
        return $true
    }

    return (Start-ClaudeWithWmi -ExePath $exe)
}

function Restart-Claude {
    try {
        Stop-Process -Name "claude" -Force -ErrorAction SilentlyContinue
    }
    catch {
    }

    Start-Sleep -Seconds 2

    $claudePath = Find-ClaudePath
    if (-not $claudePath) {
        return
    }

    if (Start-ClaudeDetached -ClaudePath $claudePath) {
        Start-Sleep -Seconds 3
        Write-Host "Claude Desktop đã khởi động lại"
    }
    else {
        Write-Host "  [Cảnh báo] Không thể tự khởi động Claude, hãy mở Claude Desktop thủ công" -ForegroundColor Yellow
    }
}

function Get-RequiredTranslationFiles {
    $required = @(
        [pscustomobject]@{ Name = "ion-dist"; Path = (Join-Path $packDir "ion-dist\$locale.json") },
        [pscustomobject]@{ Name = "desktop-shell"; Path = (Join-Path $packDir "desktop-shell\$locale.json") },
        [pscustomobject]@{ Name = "statsig"; Path = (Join-Path $packDir "statsig\$locale.json") }
    )

    foreach ($item in $required) {
        if (-not (Test-Path -LiteralPath $item.Path -PathType Leaf)) {
            $legacyPath = Join-Path $scriptDir "$($item.Name)\$locale.json"
            if (Test-Path -LiteralPath $legacyPath -PathType Leaf) {
                $item.Path = $legacyPath
            }
        }
    }

    return $required
}

function Resolve-ClaudeResources {
    $claudePath = Find-ClaudePath
    if (-not $claudePath) {
        throw "Không tìm thấy Claude Desktop"
    }

    $resourcesPath = Get-ResourcesPath -ClaudePath $claudePath
    if (-not $resourcesPath) {
        throw "Không tìm thấy thư mục resources"
    }

    return [pscustomobject]@{
        ClaudePath = $claudePath
        ResourcesPath = $resourcesPath
    }
}

function Install-LanguagePack {
    Write-Host ""
    Write-Host "=== Cài gói tiếng Việt cho Claude Desktop ==="
    Write-Host ""
    Write-Host "Không cần Python, đang cài trực tiếp bằng PowerShell."

    $required = Get-RequiredTranslationFiles
    foreach ($item in $required) {
        if (-not (Test-Path -LiteralPath $item.Path -PathType Leaf)) {
            throw "Thiếu file dịch: $($item.Path)"
        }

        $sizeKb = [math]::Floor((Get-Item -LiteralPath $item.Path).Length / 1KB)
        Write-Host ("  {0}: OK ({1}KB)" -f $item.Name, $sizeKb)
    }

    Write-Host ""
    Write-Host "[1/5] Tìm Claude Desktop..."
    $resolved = Resolve-ClaudeResources
    Write-Host "  Claude: $($resolved.ClaudePath)"

    Write-Host ""
    Write-Host "[2/5] Lấy quyền ghi..."
    $pathsToGrant = @(
        $resolved.ResourcesPath,
        (Join-Path $resolved.ResourcesPath "ion-dist"),
        (Join-Path $resolved.ResourcesPath "ion-dist\i18n"),
        (Join-Path $resolved.ResourcesPath "ion-dist\i18n\statsig"),
        (Join-Path $resolved.ResourcesPath "ion-dist\assets"),
        (Join-Path $resolved.ResourcesPath "ion-dist\assets\v1")
    )

    foreach ($path in $pathsToGrant) {
        Grant-WriteAccess -Path $path
    }

    $assetsDir = Join-Path $resolved.ResourcesPath "ion-dist\assets\v1"
    if (Test-Path -LiteralPath $assetsDir -PathType Container) {
        Get-ChildItem -LiteralPath $assetsDir -Filter "*.js" -File -ErrorAction SilentlyContinue |
            ForEach-Object { Grant-WriteAccess -Path $_.FullName }
    }

    Write-Host "  Đã xử lý quyền"

    Write-Host ""
    Write-Host "[3/5] Cài file dịch..."
    $targets = @(
        [pscustomobject]@{ Source = $required[0].Path; Target = (Join-Path $resolved.ResourcesPath "ion-dist\i18n\$locale.json") },
        [pscustomobject]@{ Source = $required[1].Path; Target = (Join-Path $resolved.ResourcesPath "$locale.json") },
        [pscustomobject]@{ Source = $required[2].Path; Target = (Join-Path $resolved.ResourcesPath "ion-dist\i18n\statsig\$locale.json") }
    )

    foreach ($target in $targets) {
        [System.IO.Directory]::CreateDirectory((Split-Path -Parent $target.Target)) | Out-Null
        Copy-Item -LiteralPath $target.Source -Destination $target.Target -Force
        $relativeTarget = $target.Target.Substring($resolved.ResourcesPath.Length).TrimStart("\")
        Write-Host "  $relativeTarget"
    }

    Write-Host ""
    Write-Host "[4/5] Đăng ký tiếng Việt..."
    [void](Patch-JsLanguage -ResourcesPath $resolved.ResourcesPath)

    Write-Host ""
    Write-Host "[5/5] Cập nhật cấu hình..."
    Update-Config -Locale $locale

    Write-Host ""
    Write-Host "=== Cài gói tiếng Việt hoàn tất ==="
    if ($NoRestart) {
        Write-Host "Hãy khởi động lại Claude Desktop thủ công để áp dụng thay đổi."
    }
    else {
        Write-Host ""
        Restart-Claude
    }
}

function Uninstall-LanguagePack {
    Write-Host ""
    Write-Host "=== Gỡ gói tiếng Việt cho Claude Desktop ==="
    Write-Host ""

    Write-Host "[1/4] Tìm Claude Desktop..."
    $resolved = Resolve-ClaudeResources
    Write-Host "  Claude: $($resolved.ClaudePath)"

    Write-Host ""
    Write-Host "[2/4] Xóa file dịch..."
    foreach ($path in @(
            (Join-Path $resolved.ResourcesPath "ion-dist\i18n\$locale.json"),
            (Join-Path $resolved.ResourcesPath "$locale.json"),
            (Join-Path $resolved.ResourcesPath "ion-dist\i18n\statsig\$locale.json")
        )) {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            Grant-WriteAccess -Path $path
            Remove-Item -LiteralPath $path -Force
        }
    }
    Write-Host "  Đã xóa file dịch"

    Write-Host ""
    Write-Host "[3/4] Khôi phục đăng ký ngôn ngữ..."
    Unpatch-JsLanguage -ResourcesPath $resolved.ResourcesPath

    Write-Host ""
    Write-Host "[4/4] Khôi phục cấu hình..."
    Update-Config -Locale $fallbackLocale

    Write-Host ""
    Write-Host "=== Gỡ gói tiếng Việt hoàn tất ==="
    if ($NoRestart) {
        Write-Host "Hãy khởi động lại Claude Desktop thủ công để áp dụng thay đổi."
    }
    else {
        Write-Host ""
        Restart-Claude
    }
}

function Extract-EnglishFiles {
    Write-Host ""
    Write-Host "=== Trích xuất văn bản tiếng Anh của Claude Desktop ==="
    Write-Host ""

    Write-Host "[1/3] Tìm Claude Desktop..."
    $resolved = Resolve-ClaudeResources
    Write-Host "  Claude: $($resolved.ClaudePath)"

    $enDir = Join-Path $scriptDir "extracted-en-US"
    $templateDir = Join-Path $scriptDir "translation-template"
    $targets = @(
        [pscustomobject]@{ Name = "ion-dist"; Source = (Join-Path $resolved.ResourcesPath "ion-dist\i18n\en-US.json") },
        [pscustomobject]@{ Name = "desktop-shell"; Source = (Join-Path $resolved.ResourcesPath "en-US.json") },
        [pscustomobject]@{ Name = "statsig"; Source = (Join-Path $resolved.ResourcesPath "ion-dist\i18n\statsig\en-US.json") }
    )

    Write-Host ""
    Write-Host "[2/3] Trích xuất nguyên văn en-US..."
    foreach ($target in $targets) {
        if (-not (Test-Path -LiteralPath $target.Source -PathType Leaf)) {
            Write-Host "  [Cảnh báo] Không tìm thấy: $($target.Source)" -ForegroundColor Yellow
            continue
        }

        $enOut = Join-Path $enDir "$($target.Name)\en-US.json"
        $templateOut = Join-Path $templateDir "$($target.Name)\$locale.json"
        [System.IO.Directory]::CreateDirectory((Split-Path -Parent $enOut)) | Out-Null
        [System.IO.Directory]::CreateDirectory((Split-Path -Parent $templateOut)) | Out-Null
        Copy-Item -LiteralPath $target.Source -Destination $enOut -Force
        Copy-Item -LiteralPath $target.Source -Destination $templateOut -Force
        Write-Host "  $($target.Name): OK"
    }

    Write-Host ""
    Write-Host "[3/3] Trích xuất hoàn tất"
    Write-Host ""
    Write-Host "Thư mục nguyên văn tiếng Anh: extracted-en-US/"
    Write-Host "Thư mục mẫu cần dịch: translation-template/"
    Write-Host ""
    Write-Host "Ghi chú khi dịch:"
    Write-Host "  1. Dịch các file $locale.json trong thư mục translation-template"
    Write-Host "  2. Chỉ sửa value của JSON, không sửa key"
    Write-Host "  3. Không xóa placeholder như {count}, {name}, %s, <b>...</b>"
    Write-Host "  4. Sau khi dịch, đặt file vào thư mục translated-vi-VN"
    Write-Host "  5. Chạy lại file cài gói tiếng Việt để cài bản mới"
}

$scriptArgs = @()
if ($Uninstall) {
    $scriptArgs += "-Uninstall"
}
if ($Extract) {
    $scriptArgs += "-Extract"
}
if ($NoRestart) {
    $scriptArgs += "-NoRestart"
}
if ($PauseAtEnd) {
    $scriptArgs += "-PauseAtEnd"
}

Ensure-Administrator -Arguments $scriptArgs

$exitCode = 0
try {
    if ($Extract) {
        Extract-EnglishFiles
    }
    elseif ($Uninstall) {
        Uninstall-LanguagePack
    }
    else {
        Install-LanguagePack
    }
}
catch {
    Write-Host ""
    Write-Host "[错误] $($_.Exception.Message)" -ForegroundColor Red
    $exitCode = 1
}
finally {
    Wait-BeforeExit
}

exit $exitCode
