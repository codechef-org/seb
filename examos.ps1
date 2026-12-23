# Exam OS Setup: download (or reuse a verified copy) + open the exam in it - Windows

[CmdletBinding()]
param(
    [string]$ContestCode = "",
    [string]$LoginToken = "",
    [string]$Uid = "",
    [string]$Date = "",
    [ValidateSet("production", "staging")]
    [string]$Environment = "production"
)

$ErrorActionPreference = "Stop"
$SetupUrl = "https://cdn.codechef.com/ExamOS/ExamOS-Setup.exe"

function Fail($msg) {
    Write-Host ""
    Write-Host "ERROR: $msg" -ForegroundColor Red
    # The Run dialog's window closes with the script, so wait until the message was read.
    Read-Host "Press Enter to close" | Out-Null
    exit 1
}

# These go into an elevated command line, so only the exact formats are accepted.
if ($ContestCode -cnotmatch '^[A-Za-z0-9_-]{1,64}$' -or $LoginToken -cnotmatch '^[a-f0-9]{64}$' -or
    $Uid -notmatch '^[0-9]{1,10}$' -or $Date -notmatch '^[0-9]{8}$') {
    Fail "This command is incomplete. Copy it again from your exam page."
}
$examHost = if ($Environment -eq "staging") { "staging.codechef.com" } else { "www.codechef.com" }
$examLink = "https://$examHost/skill-test/${ContestCode}?uid=$Uid&date=$Date&seb_login_token=$LoginToken"

function Test-Setup($path) {
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    Write-Host "Verifying $path ..."
    try { return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $expectedHash } catch { return $false }
}

# Downloads $url to $path, continuing a partial file. Not Invoke-WebRequest: its progress bar makes
# Windows PowerShell download many times slower, and it can't continue a download.
function Save-Url($url, $path) {
    $have = if (Test-Path -LiteralPath $path) { (Get-Item -LiteralPath $path).Length } else { 0 }
    $request = [Net.HttpWebRequest]::Create($url)
    $request.Timeout = 30000
    $request.ReadWriteTimeout = 30000
    if ($have -gt 0) { $request.AddRange([long]$have) }
    $response = $request.GetResponse()
    $source = $null
    $file = $null
    try {
        if ([int]$response.StatusCode -ne 206) { $have = 0 }  # the server sent the whole file
        $total = $have + $response.ContentLength
        $mode = if ($have -gt 0) { [IO.FileMode]::Append } else { [IO.FileMode]::Create }
        $source = $response.GetResponseStream()
        $file = New-Object IO.FileStream($path, $mode, [IO.FileAccess]::Write)
        $buffer = New-Object byte[] (1MB)
        $done = $have
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $nextUpdate = 0
        while (($read = $source.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $file.Write($buffer, 0, $read)
            $done += $read
            if ($clock.ElapsedMilliseconds -ge $nextUpdate -or $done -eq $total) {
                $nextUpdate = $clock.ElapsedMilliseconds + 500
                $percent = [Math]::Floor(100 * $done / $total)
                $bar = ("#" * [Math]::Floor($percent / 4)).PadRight(25, "-")
                $speed = ($done - $have) / 1MB / [Math]::Max($clock.Elapsed.TotalSeconds, 0.1)
                $line = "[{0}] {1}%  {2:N0} of {3:N0} MB  {4:N1} MB/s" -f $bar, $percent, ($done / 1MB), ($total / 1MB), $speed
                Write-Host ("`r" + $line.PadRight(70)) -NoNewline
            }
        }
        if ($done -lt $total) { throw "The connection closed early." }
    } finally {
        Write-Host ""
        if ($file) { $file.Dispose() }
        if ($source) { $source.Dispose() }
        $response.Dispose()
    }
}

Write-Host "Exam OS Setup"
Write-Host "============="
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# ---- 1. The checksum of the current release ----
# The query keeps caches from answering with the previous release's.
$expectedHash = ""
try {
    $client = New-Object Net.WebClient
    $expectedHash = ($client.DownloadString("$SetupUrl.sha256?t=$([DateTime]::UtcNow.Ticks)").Trim() -split '\s+')[0]
} catch {}
if ($expectedHash -notmatch '^[0-9A-Fa-f]{64}$') {
    Fail "Could not reach CodeChef's download server. Check your internet connection and run this again."
}

# ---- 2. Reuse a copy that is already on this PC, from an earlier run or the browser ----
$tempDir = [IO.Path]::GetTempPath()
$setupPath = Join-Path $tempDir "ExamOS-Setup.exe"
$candidates = @($setupPath)
try {
    $downloads = (New-Object -ComObject Shell.Application).NameSpace("shell:Downloads").Self.Path
    $candidates += @(Get-ChildItem -Path (Join-Path $downloads "ExamOS-Setup*.exe") -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | ForEach-Object { $_.FullName })
} catch {}
$setup = $null
foreach ($path in $candidates) {
    if (Test-Setup $path) {
        $setup = $path
        Write-Host "Already downloaded and verified."
        break
    }
}

# ---- 3. Otherwise download it ----
if (-not $setup) {
    # Named after the release, so a partial download never continues with another release.
    $partPath = Join-Path $tempDir ("ExamOS-Setup-{0}.part" -f $expectedHash.Substring(0, 12))
    Write-Host "Downloading Exam OS Setup. If it stops, run this again and it continues where it was."
    $failures = 0
    while ($true) {
        $before = if (Test-Path -LiteralPath $partPath) { (Get-Item -LiteralPath $partPath).Length } else { 0 }
        try {
            Save-Url "${SetupUrl}?v=$expectedHash" $partPath
            break
        } catch {
            $webError = $_.Exception
            while ($webError -and $webError -isnot [Net.WebException]) { $webError = $webError.InnerException }
            # 416: nothing is left to download, the last run stopped before verifying it.
            if ($webError -and $webError.Response -and [int]$webError.Response.StatusCode -eq 416) { break }
            $after = if (Test-Path -LiteralPath $partPath) { (Get-Item -LiteralPath $partPath).Length } else { 0 }
            $failures = if ($after -gt $before) { 1 } else { $failures + 1 }
            if ($failures -ge 5) { Fail "The download failed: $($_.Exception.Message) Run this again to continue it." }
            Write-Host "The download was interrupted, retrying..."
            Start-Sleep -Seconds 3
        }
    }
    if (-not (Test-Setup $partPath)) {
        Remove-Item -LiteralPath $partPath -Force -ErrorAction SilentlyContinue
        Fail "The downloaded file is damaged and was deleted. Run this again to download a new copy."
    }
    try {
        Move-Item -LiteralPath $partPath -Destination $setupPath -Force
    } catch {
        Fail "Could not replace $setupPath. Close Exam OS Setup if it is open and run this again."
    }
    $setup = $setupPath
    Write-Host "Downloaded and verified."
}

# ---- 4. Open the exam in it ----
Write-Host "Opening Exam OS Setup. Choose Yes when Windows asks for permission."
try {
    Unblock-File -LiteralPath $setup -ErrorAction SilentlyContinue  # a browser's copy would stop at SmartScreen
    Start-Process -FilePath $setup -ArgumentList "--exam `"$examLink`"" -Verb RunAs
} catch {
    Fail "Exam OS Setup did not open: $($_.Exception.Message) Run this again and choose Yes."
}
