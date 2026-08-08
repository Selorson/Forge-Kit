# run-tool.ps1 — bộ chạy chung cho MỌI công cụ khai báo trong tools.json.
#
# Đây là lý do thêm phần mềm mới không phải viết script mới:
# khai báo thêm một mục trong tools.json là dùng được ngay.
#
# Gọi từ n8n (node Execute Command):
#   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit>\adapters\run-tool.ps1" ^
#     -Tool upscale-ncnn -Job "<đường dẫn job>" -Params "{\"scale\":4}"
#
# Trả về đúng 1 dòng JSON trên stdout. exit 0 = xong, khác 0 = hỏng.

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Tool,
    [Parameter(Mandatory=$true)][string]$Job,
    [string]$In = "",
    [string]$Out = "",
    [string]$Params = "{}"
)

$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "lib\common.ps1")

$gpuMutex = $null

try {
    $cfg   = Read-ForgeConfig
    $tools = Read-ForgeTools

    $def = $tools.$Tool
    if ($null -eq $def) {
        throw "Không có công cụ '$Tool' trong tools.json. Khai báo thêm một mục rồi chạy lại."
    }

    if (-not (Test-Path $Job)) { throw "Không thấy thư mục job: $Job" }

    $p = $Params | ConvertFrom-Json
    if ($def.PSObject.Properties.Name -contains "defaults") {
        foreach ($d in $def.defaults.PSObject.Properties) {
            if (-not ($p.PSObject.Properties.Name -contains $d.Name)) {
                $p | Add-Member -NotePropertyName $d.Name -NotePropertyValue $d.Value -Force
            }
        }
    }

    # ── Đầu vào: không chỉ định thì lấy đầu ra của bước liền trước ────────────
    if ($In -eq "") {
        $In = Get-ForgeLastOutput -Job $Job
        if ($null -eq $In -or $In -eq "") { $In = Join-Path $Job "in" }
    }

    # ── Đầu ra: mỗi bước một thư mục riêng, đánh số theo thứ tự ───────────────
    if ($Out -eq "") {
        $m = Read-ForgeManifest -Job $Job
        $n = 1
        if ($m.steps) { $n = @($m.steps).Count + 1 }
        $Out = Join-Path (Join-Path $Job "steps") ("{0:D2}-{1}" -f $n, $Tool)
    }
    New-Item -ItemType Directory -Path $Out -Force | Out-Null

    # ── Thay biến ────────────────────────────────────────────────────────────
    function Resolve-Cfg([string]$s) {
        $r = [regex]::Matches($s, '\{\{cfg:([A-Za-z0-9_]+)\}\}')
        foreach ($mm in $r) {
            $key = $mm.Groups[1].Value
            $val = $cfg.$key
            if ($null -eq $val) { throw "config.json thiếu khoá '$key' (công cụ '$Tool' cần)." }
            $s = $s.Replace($mm.Value, [string]$val)
        }
        return $s
    }
    function Resolve-All([string]$s) {
        $s = Resolve-Cfg $s
        return (Expand-ForgeTemplate -Text $s -Job $Job -In $In -Out $Out -Params $p)
    }

    $exe = Resolve-All ([string]$def.exe)
    if (-not (Test-Path $exe)) {
        throw ("Chưa cài hoặc sai đường dẫn: {0} → '{1}'. Sửa lại trong config.json." -f $def.label, $exe)
    }

    $argList = @()
    foreach ($a in $def.args) {
        $v = Resolve-All ([string]$a)
        if ($v -match '\{\{p:([A-Za-z0-9_]+)\}\}') {
            throw ("Thiếu tham số '{0}' cho công cụ '{1}'." -f $Matches[1], $Tool)
        }
        if ($v -ne "") { $argList += $v }
    }

    $workDir = $Job
    if ($def.PSObject.Properties.Name -contains "cwd" -and $def.cwd) {
        $workDir = Resolve-All ([string]$def.cwd)
    }

    $timeout = 3600
    if ($def.PSObject.Properties.Name -contains "timeoutSec") { $timeout = [int]$def.timeoutSec }

    Write-ForgeLog -Job $Job -Message ("[{0}] {1} {2}" -f $Tool, $exe, ($argList -join " "))

    # ── Xếp hàng GPU: chỉ một job GPU chạy tại một thời điểm ──────────────────
    # Trên card 16GB, hai tiến trình PyTorch chạy cùng lúc là hết VRAM và cả hai cùng chết.
    if ($def.PSObject.Properties.Name -contains "gpu" -and $def.gpu -eq $true) {
        $gpuMutex = New-Object System.Threading.Mutex($false, "Global\ForgeKitGpu")
        Write-ForgeLog -Job $Job -Message "[$Tool] đang chờ tới lượt dùng GPU..."
        if (-not $gpuMutex.WaitOne([TimeSpan]::FromSeconds($timeout))) {
            throw "Chờ quá lâu tới lượt GPU (>$timeout giây) — có job khác đang chiếm."
        }
        Write-ForgeLog -Job $Job -Message "[$Tool] đã giành được GPU."
    }

    $stdout = Join-Path $Out "_stdout.log"
    $stderr = Join-Path $Out "_stderr.log"
    $started = Get-Date

    $isGui = ($def.kind -eq "gui")

    if ($isGui) {
        # Phần mềm giao diện không tự báo xong → chờ file báo hiệu.
        $waitFor = Resolve-All ([string]$def.waitFor)
        if (Test-Path $waitFor) { Remove-Item $waitFor -Force }

        Start-Process -FilePath $exe -ArgumentList $argList -WorkingDirectory $workDir | Out-Null
        Write-ForgeLog -Job $Job -Message "[$Tool] đã mở giao diện, đang chờ file $waitFor"

        $deadline = $started.AddSeconds($timeout)
        while (-not (Test-Path $waitFor)) {
            if ((Get-Date) -gt $deadline) {
                throw ("Quá hạn {0} giây mà không thấy '{1}'. Kiểm tra xem script có bị kẹt ở hộp thoại nào không — chạy tự động thì tuyệt đối không được có hộp thoại." -f $timeout, $waitFor)
            }
            Start-Sleep -Seconds 2
        }
        Write-ForgeLog -Job $Job -Message "[$Tool] thấy file báo xong."
    }
    else {
        $proc = Start-Process -FilePath $exe -ArgumentList $argList -WorkingDirectory $workDir `
                              -RedirectStandardOutput $stdout -RedirectStandardError $stderr `
                              -NoNewWindow -PassThru
        if (-not $proc.WaitForExit($timeout * 1000)) {
            try { $proc.Kill() } catch {}
            throw "Quá hạn $timeout giây, đã buộc dừng."
        }
        # Gọi thêm WaitForExit() không tham số: bản có tham số trả về ngay khi tiến trình
        # thoát, nhưng ExitCode và các luồng ra chưa chắc đã sẵn sàng — không có dòng này
        # thì ExitCode hay bị rỗng và mọi lần chạy đều bị báo hỏng oan.
        $proc.WaitForExit()
        $code = $proc.ExitCode

        if ($null -eq $code) {
            # Không đọc được mã thoát. Nhiều công cụ ncnn/CLI rơi vào trường hợp này.
            # Căn cứ thay thế: có sinh ra file trong thư mục đầu ra hay không.
            $made = @(Get-ChildItem $Out -File -Recurse -ErrorAction SilentlyContinue |
                      Where-Object { $_.Name -notlike "_*" })
            if ($made.Count -eq 0) { throw "Không đọc được mã thoát và cũng không sinh ra file nào." }
            Write-ForgeLog -Job $Job -Message "[$Tool] không đọc được mã thoát, nhưng đã sinh $($made.Count) file — coi như xong."
        }
        elseif ($code -ne 0) {
            $tail = ""
            if (Test-Path $stderr) { $tail = (Get-Content $stderr -Tail 15 -ErrorAction SilentlyContinue) -join " | " }
            throw ("Thoát với mã {0}. Dòng cuối: {1}" -f $code, $tail)
        }
    }

    $secs = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
    Write-ForgeLog -Job $Job -Message "[$Tool] xong sau $secs giây."

    $files = @()
    Get-ChildItem $Out -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "_*" } |
        ForEach-Object { $files += $_.FullName }

    Add-ForgeStep -Job $Job -Tool $Tool -OutDir $Out -Files $files -Extra @{ seconds = $secs } | Out-Null
    Write-ForgeResult -Ok $true -Tool $Tool -Job $Job -OutDir $Out -Files $files -Extra @{ seconds = $secs }
}
catch {
    $msg = $_.Exception.Message
    try { Write-ForgeLog -Job $Job -Message "[$Tool] LỖI: $msg" } catch {}
    Write-ForgeResult -Ok $false -Tool $Tool -Job $Job -Error $msg
}
finally {
    if ($null -ne $gpuMutex) {
        try { $gpuMutex.ReleaseMutex() } catch {}
        $gpuMutex.Dispose()
    }
}
