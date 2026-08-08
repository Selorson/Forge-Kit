# new-job.ps1 — tạo thư mục job cho một lần chạy dây chuyền.
# Đây là node ĐẦU TIÊN của mọi workflow n8n.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit>\adapters\new-job.ps1" -Name character-board
#
# Trả về đường dẫn job. Các node sau chỉ việc chuyền tay nhau chuỗi đó.

[CmdletBinding()]
param(
    [string]$Name = "job",
    [string]$InputDir = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "lib\common.ps1")

try {
    $safe = ($Name -replace '[^A-Za-z0-9_-]', '-')
    $job  = New-ForgeJob -Name $safe

    # Thư mục "in" là nơi đặt nguyên liệu ban đầu, nếu có.
    $in = Join-Path $job "in"
    New-Item -ItemType Directory -Path $in -Force | Out-Null
    if ($InputDir -ne "" -and (Test-Path $InputDir)) {
        Copy-Item (Join-Path $InputDir "*") $in -Recurse -Force -ErrorAction SilentlyContinue
        Write-ForgeLog -Job $job -Message "Đã chép nguyên liệu từ $InputDir"
    }

    Write-ForgeLog -Job $job -Message "Tạo job '$safe'"
    Write-ForgeResult -Ok $true -Tool "new-job" -Job $job -OutDir $in
}
catch {
    Write-ForgeResult -Ok $false -Tool "new-job" -Error $_.Exception.Message
}
