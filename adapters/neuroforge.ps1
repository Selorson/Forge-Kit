# neuroforge.ps1 — adapter gọi NeuroForge.
#
# Khác các công cụ khác ở chỗ NeuroForge là DỊCH VỤ chạy job dài (hàng chục phút),
# không thể giữ một kết nối HTTP suốt thời gian đó. Nên: gọi chạy → nhận mã lần chạy
# → hỏi trạng thái mỗi vài giây → xong thì trả kết quả.
#
# Từ ngoài nhìn vào, nó vẫn giống hệt run-tool.ps1: một lệnh, chạy xong thì thoát,
# trả 1 dòng JSON. n8n không cần biết bên trong có vòng lặp hỏi thăm.
#
# Gọi từ n8n:
#   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit>\adapters\neuroforge.ps1" ^
#     -WorkflowId 3 -Job "<đường dẫn job>" -Params "{\"channel\":\"selorson\"}"
#
# CẦN: NeuroForge phải có sẵn các địa chỉ mô tả trong NEUROFORGE-API.md.
# Chưa có thì script này báo lỗi rõ ràng chứ không treo.

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Job,
    [string]$WorkflowId = "",
    [string]$Params = "{}",
    [ValidateSet("run","resume","cancel","status")][string]$Action = "run",
    [string]$RunId = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "lib\common.ps1")

function Invoke-NF {
    param([string]$Method, [string]$Path, $Body = $null, $Cfg)
    $uri = $Cfg.neuroforge.baseUrl.TrimEnd("/") + $Path
    $headers = @{ "X-Forge-Token" = $Cfg.neuroforge.token }
    try {
        if ($null -ne $Body) {
            $json = $Body | ConvertTo-Json -Depth 12 -Compress
            return Invoke-RestMethod -Method $Method -Uri $uri -Headers $headers `
                                     -ContentType "application/json; charset=utf-8" -Body $json -TimeoutSec 30
        }
        return Invoke-RestMethod -Method $Method -Uri $uri -Headers $headers -TimeoutSec 30
    }
    catch {
        $code = ""
        if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
        if ($code -eq 404) {
            throw ("NeuroForge chưa có địa chỉ '{0}'. Đây là phần bắt buộc phải thêm vào api_server.rs — xem NEUROFORGE-API.md." -f $Path)
        }
        if ($code -eq 401 -or $code -eq 403) {
            throw "NeuroForge từ chối token. Token trong config.json phải trùng với token đặt trong NeuroForge."
        }
        throw ("Gọi NeuroForge thất bại ({0}{1}): {2}" -f $Path, $(if($code){" HTTP $code"}else{""}), $_.Exception.Message)
    }
}

try {
    $cfg = Read-ForgeConfig
    if (-not (Test-Path $Job)) { throw "Không thấy thư mục job: $Job" }

    # ── Kiểm tra sống và phiên bản ────────────────────────────────────────────
    # Hai máy cập nhật NeuroForge riêng nên rất dễ lệch phiên bản.
    # Chặn ở đây để lỗi hiện ra ngay, thay vì hỏng khó hiểu ở giữa dây chuyền.
    try {
        $h = Invoke-RestMethod -Method GET -Uri ($cfg.neuroforge.baseUrl.TrimEnd("/") + "/api/health") -TimeoutSec 10
    } catch {
        throw "NeuroForge không phản hồi ở $($cfg.neuroforge.baseUrl). App đã mở chưa?"
    }
    if ($cfg.neuroforge.minVersion) {
        $have = [version]($h.version -replace '[^0-9\.]','')
        $need = [version]$cfg.neuroforge.minVersion
        if ($have -lt $need) {
            throw ("NeuroForge trên máy này là v{0}, quy trình cần từ v{1}. Mở NeuroForge → Giới thiệu → Kiểm tra phiên bản mới." -f $have, $need)
        }
    }

    $poll = 5
    if ($cfg.neuroforge.pollSeconds) { $poll = [int]$cfg.neuroforge.pollSeconds }
    $timeout = 7200
    if ($cfg.neuroforge.timeoutSec) { $timeout = [int]$cfg.neuroforge.timeoutSec }

    # ── Các hành động phụ ─────────────────────────────────────────────────────
    if ($Action -eq "cancel") {
        if ($RunId -eq "") { throw "Cần -RunId để huỷ." }
        Invoke-NF -Method POST -Path "/api/run/$RunId/cancel" -Cfg $cfg | Out-Null
        Write-ForgeResult -Ok $true -Tool "neuroforge" -Job $Job -Extra @{ runId = $RunId; action = "cancel" }
    }
    if ($Action -eq "status") {
        if ($RunId -eq "") { throw "Cần -RunId để hỏi trạng thái." }
        $s = Invoke-NF -Method GET -Path "/api/run/$RunId" -Cfg $cfg
        Write-ForgeResult -Ok $true -Tool "neuroforge" -Job $Job -Extra $s
    }

    # ── Bắt đầu hoặc đi tiếp ──────────────────────────────────────────────────
    if ($Action -eq "resume") {
        if ($RunId -eq "") { throw "Cần -RunId để chạy tiếp." }
        Invoke-NF -Method POST -Path "/api/run/$RunId/resume" -Cfg $cfg | Out-Null
        Write-ForgeLog -Job $Job -Message "[neuroforge] chạy tiếp lần chạy $RunId"
    }
    else {
        if ($WorkflowId -eq "") { throw "Cần -WorkflowId. Xem danh sách bằng GET /api/workflows." }
        $out = Join-Path (Join-Path $Job "steps") "neuroforge-$WorkflowId"
        New-Item -ItemType Directory -Path $out -Force | Out-Null

        $body = @{
            workflowId = $WorkflowId
            jobDir     = $Job
            outDir     = $out
            params     = ($Params | ConvertFrom-Json)
        }
        $r = Invoke-NF -Method POST -Path "/api/run" -Body $body -Cfg $cfg
        $RunId = [string]$r.runId
        if ($RunId -eq "") { throw "NeuroForge không trả về runId." }
        Write-ForgeLog -Job $Job -Message "[neuroforge] bắt đầu workflow $WorkflowId, lần chạy $RunId"
    }

    # ── Hỏi thăm cho tới khi xong ─────────────────────────────────────────────
    $deadline = (Get-Date).AddSeconds($timeout)
    $last = ""
    while ($true) {
        if ((Get-Date) -gt $deadline) {
            try { Invoke-NF -Method POST -Path "/api/run/$RunId/cancel" -Cfg $cfg | Out-Null } catch {}
            throw "Quá hạn $timeout giây, đã yêu cầu NeuroForge huỷ lần chạy $RunId."
        }
        Start-Sleep -Seconds $poll
        $s = Invoke-NF -Method GET -Path "/api/run/$RunId" -Cfg $cfg

        if ($s.stage -and $s.stage -ne $last) {
            $last = $s.stage
            Write-ForgeLog -Job $Job -Message "[neuroforge] $($s.status) — $($s.stage)"
        }

        switch ($s.status) {
            "done" {
                $od = $Job
                if ($s.outDir) { $od = [string]$s.outDir }
                $files = @()
                if (Test-Path $od) {
                    Get-ChildItem $od -File -Recurse -ErrorAction SilentlyContinue |
                        Where-Object { $_.Name -notlike "_*" } |
                        ForEach-Object { $files += $_.FullName }
                }
                Add-ForgeStep -Job $Job -Tool "neuroforge" -OutDir $od -Files $files -Extra @{ runId = $RunId; workflowId = $WorkflowId } | Out-Null
                Write-ForgeResult -Ok $true -Tool "neuroforge" -Job $Job -OutDir $od -Files $files -Extra @{ runId = $RunId }
            }
            "error" {
                throw ("NeuroForge báo lỗi ở '{0}': {1}" -f $s.stage, $s.error)
            }
            "cancelled" {
                throw "Lần chạy $RunId đã bị huỷ."
            }
            "waiting" {
                # Chế độ từng chặng: NeuroForge dừng lại chờ lệnh đi tiếp.
                # Trả quyền về cho n8n để nó xen công việc khác vào giữa,
                # rồi gọi lại script này với -Action resume -RunId <mã>.
                Add-ForgeStep -Job $Job -Tool "neuroforge" -OutDir ([string]$s.outDir) -Extra @{ runId = $RunId; stage = $s.stage } | Out-Null
                Write-ForgeResult -Ok $true -Tool "neuroforge" -Job $Job -OutDir ([string]$s.outDir) `
                                  -Extra @{ runId = $RunId; status = "waiting"; stage = $s.stage }
            }
        }
    }
}
catch {
    $msg = $_.Exception.Message
    try { Write-ForgeLog -Job $Job -Message "[neuroforge] LỖI: $msg" } catch {}
    Write-ForgeResult -Ok $false -Tool "neuroforge" -Job $Job -Error $msg
}
