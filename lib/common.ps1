# common.ps1 — hàm dùng chung cho mọi adapter.
# Viết cho Windows PowerShell 5.1 (không dùng ?? ?: hay -AsHashtable).
#
# QUY TẮC VÀNG: stdout CHỈ chứa đúng 1 dòng JSON kết quả.
# Mọi log, cảnh báo, tiến độ đều ghi vào file trong thư mục job — không in ra stdout.
# Nếu vi phạm, n8n sẽ không đọc được kết quả.

$ErrorActionPreference = "Stop"

function Get-ForgeRoot {
    return (Split-Path -Parent $PSScriptRoot)
}

function Read-ForgeConfig {
    $root = Get-ForgeRoot
    $path = Join-Path $root "config.json"
    if (-not (Test-Path $path)) {
        throw "Thiếu config.json. Chép config.example.json thành config.json rồi sửa đường dẫn cho đúng máy này."
    }
    return (Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Read-ForgeTools {
    $root = Get-ForgeRoot
    $path = Join-Path $root "tools.json"
    if (-not (Test-Path $path)) { throw "Thiếu tools.json ở $root" }
    return (Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

# ── Thư mục job ──────────────────────────────────────────────────────────────
# Mỗi lần chạy dây chuyền = 1 thư mục. Mọi bước đọc và ghi ở đây.
# n8n chỉ chuyền tay nhau đường dẫn này, không chuyền dữ liệu.

function New-ForgeJob {
    param([string]$Name = "job")
    $cfg  = Read-ForgeConfig
    $id   = (Get-Date -Format "yyyyMMdd-HHmmss") + "-" + $Name
    $path = Join-Path $cfg.jobsRoot $id
    New-Item -ItemType Directory -Path $path -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $path "steps") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $path "out")   -Force | Out-Null

    $meta = [ordered]@{
        id        = $id
        name      = $Name
        createdAt = (Get-Date).ToString("o")
        steps     = @()
    }
    Save-ForgeManifest -Job $path -Manifest $meta
    return $path
}

function Get-ForgeManifestPath {
    param([Parameter(Mandatory=$true)][string]$Job)
    return (Join-Path $Job "manifest.json")
}

function Read-ForgeManifest {
    param([Parameter(Mandatory=$true)][string]$Job)
    $p = Get-ForgeManifestPath -Job $Job
    if (-not (Test-Path $p)) { throw "Không tìm thấy manifest.json trong $Job" }
    return (Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Save-ForgeManifest {
    param(
        [Parameter(Mandatory=$true)][string]$Job,
        [Parameter(Mandatory=$true)]$Manifest
    )
    $p = Get-ForgeManifestPath -Job $Job
    $Manifest | ConvertTo-Json -Depth 12 | Out-File -FilePath $p -Encoding utf8 -Force
}

# Ghi lại kết quả 1 bước vào manifest, để bước sau (và người) đọc được.
function Add-ForgeStep {
    param(
        [Parameter(Mandatory=$true)][string]$Job,
        [Parameter(Mandatory=$true)][string]$Tool,
        [Parameter(Mandatory=$true)][string]$OutDir,
        [string[]]$Files = @(),
        $Extra = $null
    )
    $m = Read-ForgeManifest -Job $Job
    $step = [ordered]@{
        tool       = $Tool
        outDir     = $OutDir
        files      = $Files
        finishedAt = (Get-Date).ToString("o")
    }
    if ($null -ne $Extra) { $step.extra = $Extra }

    $list = @()
    if ($m.steps) { $list = @($m.steps) }
    $list += $step

    $out = [ordered]@{}
    foreach ($prop in $m.PSObject.Properties) {
        if ($prop.Name -ne "steps") { $out[$prop.Name] = $prop.Value }
    }
    $out["steps"] = $list
    Save-ForgeManifest -Job $Job -Manifest $out
    return $step
}

# Lấy thư mục output của bước gần nhất do tool nào đó tạo ra.
# Nhờ hàm này mà bước sau không cần biết bước trước đặt file ở đâu.
function Get-ForgeLastOutput {
    param(
        [Parameter(Mandatory=$true)][string]$Job,
        [string]$Tool = ""
    )
    $m = Read-ForgeManifest -Job $Job
    if (-not $m.steps) { return $null }
    $steps = @($m.steps)
    for ($i = $steps.Count - 1; $i -ge 0; $i--) {
        if ($Tool -eq "" -or $steps[$i].tool -eq $Tool) { return $steps[$i].outDir }
    }
    return $null
}

# ── Log ──────────────────────────────────────────────────────────────────────

function Write-ForgeLog {
    param(
        [Parameter(Mandatory=$true)][string]$Job,
        [Parameter(Mandatory=$true)][string]$Message
    )
    $line = "[" + (Get-Date -Format "HH:mm:ss") + "] " + $Message
    Add-Content -Path (Join-Path $Job "run.log") -Value $line -Encoding UTF8
}

# ── Kết quả trả về cho n8n ───────────────────────────────────────────────────
# Luôn là 1 dòng JSON trên stdout. exit 0 = thành công, khác 0 = thất bại.

function Write-ForgeResult {
    param(
        [Parameter(Mandatory=$true)][bool]$Ok,
        [string]$Tool = "",
        [string]$Job = "",
        [string]$OutDir = "",
        [string[]]$Files = @(),
        [string]$Error = "",
        $Extra = $null
    )
    $r = [ordered]@{
        ok     = $Ok
        tool   = $Tool
        job    = $Job
        outDir = $OutDir
        files  = $Files
    }
    if ($Error -ne "")   { $r.error = $Error }
    if ($null -ne $Extra) { $r.extra = $Extra }

    Write-Output ($r | ConvertTo-Json -Depth 12 -Compress)
    if ($Ok) { exit 0 } else { exit 1 }
}

# ── Thay thế biến trong chuỗi ────────────────────────────────────────────────
# Hỗ trợ: {{job}} {{in}} {{out}} {{p:tênThamSố}}
# Dùng cho cả dòng lệnh trong tools.json lẫn file .jsx/.py có sẵn.

function Expand-ForgeTemplate {
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Text,
        [string]$Job = "",
        [string]$In = "",
        [string]$Out = "",
        $Params = $null
    )
    $s = $Text
    $s = $s.Replace("{{job}}", $Job).Replace("{{in}}", $In).Replace("{{out}}", $Out)
    if ($null -ne $Params) {
        foreach ($prop in $Params.PSObject.Properties) {
            $s = $s.Replace("{{p:" + $prop.Name + "}}", [string]$prop.Value)
        }
    }
    return $s
}
