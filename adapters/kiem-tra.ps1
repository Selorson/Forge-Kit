# kiem-tra.ps1 — soi toàn bộ mắt xích, nói rõ cái gì sẵn sàng cái gì chưa.
#
# Chạy bất cứ lúc nào thấy dây chuyền hỏng mà chưa rõ hỏng ở đâu:
#   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit>\adapters\kiem-tra.ps1"
#
# Không sửa gì, không chạy job nào — chỉ nhìn và báo cáo.

[CmdletBinding()]
param([switch]$Json)

$ErrorActionPreference = "Continue"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "lib\common.ps1")

$ket = @()
function Ghi($muc, $trangThai, $chiTiet) {
    $script:ket += [PSCustomObject]@{ muc = $muc; trangThai = $trangThai; chiTiet = $chiTiet }
}

# ── 1. Cấu hình ──────────────────────────────────────────────────────────────
$cfg = $null
try {
    $cfg = Read-ForgeConfig
    Ghi "config.json" "OK" "đọc được"
} catch {
    Ghi "config.json" "HỎNG" $_.Exception.Message
}

if ($cfg) {
    if (-not $cfg.jobsRoot -or -not (Test-Path $cfg.jobsRoot)) {
        Ghi "Thư mục job" "HỎNG" "không thấy $($cfg.jobsRoot)"
    } else {
        $n = @(Get-ChildItem $cfg.jobsRoot -Directory -ErrorAction SilentlyContinue).Count
        Ghi "Thư mục job" "OK" "$($cfg.jobsRoot) — $n job cũ"
    }

    if ($cfg.neuroforge.token -like "*DAT-MOT-CHUOI*" -or [string]::IsNullOrWhiteSpace($cfg.neuroforge.token)) {
        Ghi "Token" "CHƯA ĐẶT" "cổng 3030 đang mở cho bất kỳ ai gọi được vào máy — vá trước khi mở tunnel"
    } else {
        Ghi "Token" "OK" "đã đặt ($($cfg.neuroforge.token.Length) ký tự)"
    }
}

# ── 2. NeuroForge ────────────────────────────────────────────────────────────
if ($cfg) {
    $base = $cfg.neuroforge.baseUrl.TrimEnd("/")
    try {
        $h = Invoke-RestMethod -Method GET -Uri "$base/api/health" -TimeoutSec 8
        $co = $h.version
        $can = $cfg.neuroforge.minVersion
        if ($can -and ([version]($co -replace '[^0-9\.]','') -lt [version]$can)) {
            Ghi "NeuroForge" "CŨ" "đang chạy v$co, quy trình cần từ v$can — vào Giới thiệu bấm Kiểm tra phiên bản mới"
        } else {
            Ghi "NeuroForge" "OK" "v$co tại $base"
        }

        # Bốn địa chỉ điều khiển đã có chưa? Gọi bừa một runId không tồn tại:
        # 404 kèm JSON của mình = địa chỉ ĐÃ CÓ. 404 kiểu axum = CHƯA CÓ.
        $head = @{}
        if ($cfg.neuroforge.token -and $cfg.neuroforge.token -notlike "*DAT-MOT-CHUOI*") {
            $head["X-Forge-Token"] = $cfg.neuroforge.token
        }
        try {
            $null = Invoke-RestMethod -Method GET -Uri "$base/api/run/khong-co-that" -Headers $head -TimeoutSec 8
            Ghi "Địa chỉ /api/run" "OK" "đã có"
        } catch {
            # Dùng curl fallback vì PowerShell GetResponseStream() rỗng với chunked 404.
            $body = ""
            try { $body = (New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() } catch {}
            if (-not $body) {
                try { $body = (curl.exe -s "$base/api/run/khong-co-that" 2>$null) } catch {}
            }
            # So khớp ASCII-safe: nếu server trả JSON có "success":false thì route ĐÃ CÓ
            if ($body -match '"success"\s*:\s*false') { Ghi "Địa chỉ /api/run" "OK" "đã có (trả lỗi đúng định dạng)" }
            elseif ($body -like "*X-Forge-Token*")    { Ghi "Địa chỉ /api/run" "OK" "đã có, đang đòi token" }
            else { Ghi "Địa chỉ /api/run" "CHƯA CÓ" "cần build bản NeuroForge mới — xem NEUROFORGE-API.md" }
        }
    } catch {
        Ghi "NeuroForge" "KHÔNG CHẠY" "không phản hồi ở $base — mở app lên và đăng nhập"
    }
}

# ── 3. n8n ───────────────────────────────────────────────────────────────────
$n8nCmd = Get-Command n8n -ErrorAction SilentlyContinue
if ($n8nCmd) { Ghi "Lệnh n8n" "OK" $n8nCmd.Source } else { Ghi "Lệnh n8n" "THIẾU" "npm install -g n8n@2.26.0" }
try {
    $null = Invoke-WebRequest "http://127.0.0.1:5678/rest/settings" -TimeoutSec 8 -UseBasicParsing
    Ghi "n8n đang chạy" "OK" "cổng 5678"
} catch {
    Ghi "n8n đang chạy" "KHÔNG" "chạy Start_n8n.bat (mất 60-90 giây, đừng tắt sớm)"
}

# ── 4. Công cụ trong tools.json ──────────────────────────────────────────────
if ($cfg) {
    $tools = $null
    try { $tools = Read-ForgeTools } catch { Ghi "tools.json" "HỎNG" $_.Exception.Message }
    if ($tools) {
        $san = @(); $chua = @()
        foreach ($p in $tools.PSObject.Properties) {
            if ($p.Name -eq "_doc") { continue }
            $exe = [string]$p.Value.exe
            foreach ($mm in [regex]::Matches($exe, '\{\{cfg:([A-Za-z0-9_]+)\}\}')) {
                $v = $cfg.($mm.Groups[1].Value)
                if ($null -ne $v) { $exe = $exe.Replace($mm.Value, [string]$v) }
            }
            if ($exe -and (Test-Path $exe)) { $san += $p.Name } else { $chua += $p.Name }
        }
        Ghi "Công cụ sẵn sàng" "OK" ($san -join ", ")
        if ($chua.Count) { Ghi "Công cụ chưa cài" "CHỜ" ($chua -join ", ") }
    }
}

# ── In kết quả ───────────────────────────────────────────────────────────────
if ($Json) {
    $ket | ConvertTo-Json -Depth 5 -Compress
    exit 0
}

Write-Host ""
Write-Host "  KIỂM TRA DÂY CHUYỀN" -ForegroundColor Cyan
Write-Host ("  " + ("─" * 68)) -ForegroundColor DarkGray
foreach ($r in $ket) {
    $mau = switch ($r.trangThai) {
        "OK"      { "Green" }
        "CHỜ"     { "DarkGray" }
        default   { "Yellow" }
    }
    Write-Host ("  {0,-22} {1,-12}" -f $r.muc, $r.trangThai) -ForegroundColor $mau -NoNewline
    Write-Host $r.chiTiet -ForegroundColor DarkGray
}
Write-Host ""

$xau = @($ket | Where-Object { $_.trangThai -notin @("OK", "CHỜ") })
if ($xau.Count -eq 0) {
    Write-Host "  Tất cả mắt xích đã thông." -ForegroundColor Green
} else {
    Write-Host "  $($xau.Count) chỗ cần xử lý trước khi dây chuyền chạy được." -ForegroundColor Yellow
}
Write-Host ""
