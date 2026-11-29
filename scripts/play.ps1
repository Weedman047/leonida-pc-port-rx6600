# Starts the title with the settings this fork is played with (README.md, "How to run it").
#   scripts\play.ps1 -Exe <path of your own copy's executable>
# -Safe         without the newer, faster ways (the first thing to try when something is wrong)
# -RayTracing   the title's own ray-traced indirect light: lit interiors, about a third slower
# -Build        target\diag (the default, the build all measurements are of) or target\release
# -Fullscreen   request DXGI exclusive fullscreen
# -Windowed     use a decorated window up to 1600x900
# -Native       use the original presentation and upscaling path
# -NoFrameGeneration   keep FidelityFX upscaling and disable interpolation
# -FidelityFxDir       AMD SDK 2.4 signedbin folder if installed elsewhere
# -WarmShaders  warm up to 128 previously used pipelines before running
# -More         other settings: -More @{VICTORY_PANEL='1'}
# Run it from a normal window, not as administrator: the driver then keeps its shader cache elsewhere.
param(
    [Parameter(Mandatory)][string]$Exe,
    [switch]$Safe,
    [switch]$RayTracing,
    [ValidateSet('series-s', 'series-x')][string]$ConsoleProfile = 'series-s',
    [switch]$Fullscreen,
    [switch]$Windowed,
    [string]$WindowMax = '1280x720',
    [switch]$WarmShaders = $true,
    [switch]$Native,
    [switch]$SimpleUpscale,
    [switch]$NoFrameGeneration,
    [switch]$NoOverlay,
    [switch]$NoLog,
    [string]$LogDir,
    [switch]$PrepareOnly,
    [ValidateSet('auto', 'fsr3', 'fsr4')][string]$Upscaler = 'fsr4',
    [string]$FidelityFxDir,
    [ValidateSet('diag', 'release')][string]$Build = 'diag',
    [hashtable]$More = @{}
)
$settings = @{
    VICTORY_DISPLAY_MODE = '1920x1080'
    VICTORY_BORDERLESS = if ($Fullscreen -or $Windowed -or $ConsoleProfile -ne 'series-s') { '0' } else { '1' }
    VICTORY_AMBIENT_HISTORY_LIMIT = '0'
    VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_RELAY = '2'; VICTORY_WIDE_BACK = '1'; VICTORY_CARD_REHASH_RUNS = '1'
    VICTORY_JOIN_COPIES = '1'; VICTORY_INDIRECT_WINDOW = '1'; VICTORY_RELAY_COPY = '1'; VICTORY_CARD_STEPS = '2'
    VICTORY_INDIRECT_BATCH = '2'; VICTORY_MAP_THREADS = '1'; VICTORY_TITLE_PRIORITIES = '0'; VICTORY_CARD_AWAKE = '1'
    VICTORY_SHOW_AFTER = '1'; VICTORY_AMBIENT = '0.8'; VICTORY_D3D12_DRED = 'light'; VICTORY_SKIP_PIPELINES = 'none'
    VICTORY_PANEL = if ($NoOverlay) { '0' } else { '1' }
}
if ($Windowed -or ($ConsoleProfile -ne 'series-s' -and !$Fullscreen)) {
    $settings.VICTORY_WINDOW_MAX = $WindowMax
}
if ($Safe) {
    $settings.VICTORY_UNDER_WIDE = '0'
    $settings.VICTORY_LAND_ECHO = '0'
} else {
    $settings.VICTORY_THIN = '1'
    $settings.VICTORY_UPLOAD_AHEAD = '1'
    $settings.VICTORY_JOIN_PARTS = '4'
    $settings.VICTORY_TEXTURE_STAGE_MS = '16'
    if ($ConsoleProfile -eq 'series-s') {
        # Point 1: Exact descriptor marks without per-submission write-watch scans (-35 ms/frame)
        $settings.VICTORY_PORT_DESCRIPTORS = '1'
        $settings.VICTORY_PORT_DESCRIPTORS_EVERY = '16'
        $settings.VICTORY_PORT_GUARD = '1'
        $settings.VICTORY_PORT_JOURNAL = '1'
        $settings.VICTORY_PORT_CONSTANTS = '1'
        $settings.VICTORY_HEAP_SYNC_EARLY = '2'

        # Point 2: Offload >= 1 MiB shader-written buffers to GPU VRAM compute comparison (-35 ms/frame)
        $settings.VICTORY_CARD_BUFFERS_MB = '768'
        $settings.VICTORY_CARD_BUFFERS_MIN_KB = '1024'
        $settings.VICTORY_CARD_SMALL_MB = '256'
        $settings.VICTORY_MEMORY_CARD_MB = '256'
        $settings.VICTORY_SNAPSHOT_POOL = '64'

        # Point 3: Spread heap buffer revalidation over 32 passes & boost worker threads (-20 ms/frame)
        $settings.VICTORY_HEAP_ROUND = '32'
        $settings.VICTORY_VIEW_THREADS = '6'
        $settings.VICTORY_UNDER_THREADS = '6'
        $settings.VICTORY_LAND_THREADS = '6'
        $settings.VICTORY_LAND_SKIP = '1'
        $settings.VICTORY_PIPELINE_WORKERS = '4'

        # Point 4 (v5 fix): sem teto de texturas (causava ghosting granulado e 3 fps ao girar a camera)
        # VICTORY_TEXTURE_BUDGET_MB / KEEP_FREED=0 / RIPE_BLOCKS=2 removidos de proposito
        $settings.VICTORY_CARD_ROOM_FOR_TARGETS_MB = '1536'
        $settings.VICTORY_WINDOW_KB = '512'
        $settings.VICTORY_WINDOW_TAILS = '1'
        $settings.VICTORY_COPY_BESIDE = '1'
        $settings.VICTORY_STORE_BESIDE = '1'

        # Point 6 (v5 fix): fill de upload esperava 94 ms/frame por uma copia "no lugar"
        $settings.VICTORY_PLACED_ORDER = '1'
        # Leitura AVX2 in-place dos registros do heap (antes 90-155 ms/frame)
        $settings.VICTORY_SYNC_IN_PLACE = '1'
    }
}
if ($Fullscreen) { $settings.VICTORY_FULLSCREEN = '1' }
if ($RayTracing) { $settings.VICTORY_BVH_BUILDER = '1' }
if ($SimpleUpscale) {
    $settings.VICTORY_FFX_SIMPLE = '1'
} elseif (-not ($Native -or $Safe) -and $ConsoleProfile -eq 'series-s') {
    if (-not $FidelityFxDir) { $FidelityFxDir = $env:VICTORY_FFX_DIR }
    if (-not $FidelityFxDir -and $env:LOCALAPPDATA) {
        $FidelityFxDir = Join-Path $env:LOCALAPPDATA 'victory\fidelityfx-sdk-2.4.0\FidelityFX-SDK-2.4.0\Kits\FidelityFX\signedbin'
    }
    $sdk = if ($FidelityFxDir) { Resolve-Path -LiteralPath $FidelityFxDir -ErrorAction SilentlyContinue }
    $frameGeneration = -not ($NoFrameGeneration -or $Fullscreen)
    $names = @('amd_fidelityfx_loader_dx12.dll', 'amd_fidelityfx_upscaler_dx12.dll')
    if ($frameGeneration) { $names += 'amd_fidelityfx_framegeneration_dx12.dll' }
    if ($sdk) {
        foreach ($name in $names) {
            $file = Join-Path $sdk.Path $name
            $signature = if (Test-Path -LiteralPath $file -PathType Leaf) {
                Get-AuthenticodeSignature -LiteralPath $file
            }
            if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=Advanced Micro Devices') {
                $sdk = $null
                break
            }
        }
    }
    if ($sdk) {
        $settings.VICTORY_FFX_DIR = $sdk.Path
        $settings.VICTORY_FFX_UPSCALER = $Upscaler
        $settings.VICTORY_FRAMEGEN = if ($frameGeneration) { '1' } else { '0' }
        if ($WarmShaders -and $Upscaler -eq 'fsr4') { $settings.VICTORY_FFX_WARM = '1' }
        $settings.VICTORY_CARD_BUFFERS_MB = '768'
        $settings.VICTORY_CARD_BUFFERS_MIN_KB = '1024'
        $settings.VICTORY_CARD_SMALL_MB = '256'
        $settings.VICTORY_UNDER_WIDE = '0'
        $settings.VICTORY_LAND_ECHO = '0'
        $settings.VICTORY_LAND_THREADS = '8'
    } else {
        Write-Warning 'AMD-signed FidelityFX SDK 2.4 DLLs were not found. Starting with the original presentation path.'
    }
}
foreach ($k in $More.Keys) { $settings[$k] = $More[$k] }

$victory = Join-Path $PSScriptRoot "..\target\$Build\victory.exe"
if ($settings.VICTORY_FFX_DIR) {
    $validatedBuild = Join-Path $PSScriptRoot "..\target\ffx-perf-validated\$Build\victory.exe"
    $sdkBuild = Join-Path $PSScriptRoot "..\target\fidelityfx\$Build\victory.exe"
    if (Test-Path -LiteralPath $validatedBuild -PathType Leaf) {
        $victory = $validatedBuild
    } elseif (!(Test-Path -LiteralPath $victory -PathType Leaf) -and (Test-Path -LiteralPath $sdkBuild -PathType Leaf)) {
        $victory = $sdkBuild
    }
}
if (-not (Test-Path $victory)) { Write-Host "No $victory. Build it first (README.md)."; return }
if (-not (Test-Path $Exe)) { Write-Host "No $Exe."; return }
if ($PrepareOnly) {
    [pscustomobject]@{
        executable = (Resolve-Path -LiteralPath $victory).Path
        upscaler = $settings.VICTORY_FFX_UPSCALER
        sdk = $settings.VICTORY_FFX_DIR
        frame_generation = $settings.VICTORY_FRAMEGEN -eq '1'
        warm_shaders = [bool]$WarmShaders
        display_mode = $settings.VICTORY_DISPLAY_MODE
        window_max = $settings.VICTORY_WINDOW_MAX
        memory_window_kib = $settings.VICTORY_WINDOW_KB
        compact_tails = $settings.VICTORY_WINDOW_TAILS -eq '1'
        borderless = $settings.VICTORY_BORDERLESS -eq '1' -and $settings.VICTORY_FULLSCREEN -ne '1'
    } | ConvertTo-Json
    return
}

# Point 5: Clean up any leaked/orphaned victory.exe processes from previous interrupted runs
$existing = @(Get-Process -Name 'victory' -ErrorAction SilentlyContinue)
if ($existing.Count -gt 0) {
    Write-Host "Encerrando $($existing.Count) processo(s) victory.exe orfao(s) em segundo plano..." -ForegroundColor Yellow
    $existing | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
}

# (Other settings left over in this window go; where your files are stays.)
$paths = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR'
Get-ChildItem Env:VICTORY_* | Where-Object { $_.Name -notin $paths } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
foreach ($k in $settings.Keys) { Set-Item "Env:$k" $settings[$k] }
$Exe = (Resolve-Path $Exe).Path
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$portRoot = (Resolve-Path (Join-Path $repoRoot '..')).Path
if (-not $LogDir) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $LogDir = Join-Path $portRoot "logs\session-$stamp"
}
Push-Location $repoRoot   # victory.toml is looked for here
try {
    if ($WarmShaders) {
        & $victory warm --used --jobs 2 --limit 128
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    if ($NoLog) {
        & $victory run $Exe --execute --console $ConsoleProfile
    } else {
        New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
        $latestLink = Join-Path (Split-Path $LogDir -Parent) 'latest.txt'
        Set-Content -LiteralPath $latestLink -Value $LogDir -Encoding UTF8
        $consoleLog = Join-Path $LogDir 'console.log'
        $errorsLog = Join-Path $LogDir 'errors.log'
        $memoryCsv = Join-Path $LogDir 'memory.csv'
        $summaryJson = Join-Path $LogDir 'summary.json'
        $settingsJson = Join-Path $LogDir 'settings.json'
        $settings | ConvertTo-Json | Set-Content -LiteralPath $settingsJson -Encoding UTF8
        "timestamp_utc,cpu_percent,private_mib,working_set_mib,commit_used_mib,commit_limit_mib,commit_available_mib,avail_phys_mib" | Set-Content -LiteralPath $memoryCsv -Encoding UTF8

        Write-Host "=================================================================" -ForegroundColor Cyan
        Write-Host " Gravando logs completos e telemetria v5 desta sessao em:" -ForegroundColor Cyan
        Write-Host "   $LogDir" -ForegroundColor Yellow
        Write-Host " Overlay HUD na tela: ATIVO (Pressione F3 no jogo para ocultar/mostrar)" -ForegroundColor Green
        Write-Host "=================================================================" -ForegroundColor Cyan

        $parentPid = $PID
        $monitorJob = Start-Job -ArgumentList $memoryCsv, $parentPid -ScriptBlock {
            param($csvPath, $ownerPid)
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class MemInfo {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public class MEMORYSTATUSEX {
        public uint dwLength;
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
        public MEMORYSTATUSEX() { this.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX)); }
    }
    [return: MarshalAs(UnmanagedType.Bool)]
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool GlobalMemoryStatusEx([In, Out] MEMORYSTATUSEX lpBuffer);
}
"@
            $prevCpu = $null
            $prevTime = $null
            $cores = [Environment]::ProcessorCount
            while ($true) {
                if (-not (Get-Process -Id $ownerPid -ErrorAction SilentlyContinue)) {
                    break
                }
                $p = Get-Process -Name 'victory' -ErrorAction SilentlyContinue | Sort-Object WorkingSet64 -Descending | Select-Object -First 1
                if ($p) {
                    $now = [DateTime]::UtcNow
                    $cpuPct = 0.0
                    $totCpu = $p.TotalProcessorTime.TotalSeconds
                    if ($null -ne $prevCpu -and $null -ne $prevTime) {
                        $dt = ($now - $prevTime).TotalSeconds
                        if ($dt -gt 0.1 -and $totCpu -ge $prevCpu) {
                            $cpuPct = [math]::Round((($totCpu - $prevCpu) / ($dt * $cores)) * 100.0, 1)
                        }
                    }
                    $prevCpu = $totCpu
                    $prevTime = $now
                    $ms = New-Object MemInfo+MEMORYSTATUSEX
                    [MemInfo]::GlobalMemoryStatusEx($ms) | Out-Null
                    $priv = [int]($p.PrivateMemorySize64 / 1MB)
                    $ws = [int]($p.WorkingSet64 / 1MB)
                    $commitLimit = [int]($ms.ullTotalPageFile / 1MB)
                    $commitAvail = [int]($ms.ullAvailPageFile / 1MB)
                    $commitUsed = $commitLimit - $commitAvail
                    $availPhys = [int]($ms.ullAvailPhys / 1MB)
                    $line = "{0},{1},{2},{3},{4},{5},{6},{7}" -f $now.ToString("o"), $cpuPct.ToString([Globalization.CultureInfo]::InvariantCulture), $priv, $ws, $commitUsed, $commitLimit, $commitAvail, $availPhys
                    Add-Content -LiteralPath $csvPath -Value $line -Encoding UTF8
                }
                Start-Sleep -Seconds 2
            }
        }

        try {
            & $victory run $Exe --execute --console $ConsoleProfile 2>&1 | Tee-Object -FilePath $consoleLog
        } finally {
            Stop-Job -Job $monitorJob -ErrorAction SilentlyContinue
            Remove-Job -Job $monitorJob -Force -ErrorAction SilentlyContinue
            Get-Process -Name 'victory' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $consoleLog) {
                $inv = [Globalization.CultureInfo]::InvariantCulture
                $rawText = Get-Content -LiteralPath $consoleLog -Raw -ErrorAction SilentlyContinue
                # Strip ANSI escape codes and collapse soft line-wraps inside telemetry entries
                $cleanText = [regex]::Replace($rawText, '\x1b\[[0-9;]*[a-zA-Z]', '')
                $cleanText = [regex]::Replace($cleanText, '\r?\n(?!\d{4}-\d{2}-\d{2}T)', ' ')
                $avgMatch = {
                    param([string]$pattern, [int]$group = 1)
                    $m = [regex]::Matches($cleanText, $pattern)
                    $vals = @($m | ForEach-Object { [double]::Parse($_.Groups[$group].Value, $inv) })
                    if ($vals.Count -gt 0) { [math]::Round(($vals | Measure-Object -Average).Average, 2) } else { $null }
                }
                $maxMatch = {
                    param([string]$pattern, [int]$group = 1)
                    $m = [regex]::Matches($cleanText, $pattern)
                    $vals = @($m | ForEach-Object { [double]::Parse($_.Groups[$group].Value, $inv) })
                    if ($vals.Count -gt 0) { [math]::Round(($vals | Measure-Object -Maximum).Maximum, 2) } else { $null }
                }
                $cleanText -split '\r?\n' | Where-Object { $_ -match 'WARN|ERROR|panic|exception|fault|removed|missing|crashed|failed' } | Set-Content -LiteralPath $errorsLog -Encoding UTF8
                $fpsMatches = [regex]::Matches($cleanText, '([0-9]+\.[0-9]+)\s*fps')
                $fpsValues = @($fpsMatches | ForEach-Object { [double]::Parse($_.Groups[1].Value, $inv) })
                $memRows = @(Import-Csv -LiteralPath $memoryCsv -ErrorAction SilentlyContinue)
                $summary = [ordered]@{
                    session_dir = $LogDir
                    finished_utc = [DateTime]::UtcNow.ToString("o")
                    fps_samples = $fpsValues.Count
                    avg_fps = if ($fpsValues.Count -gt 0) { [math]::Round(($fpsValues | Measure-Object -Average).Average, 2) } else { $null }
                    min_fps = if ($fpsValues.Count -gt 0) { [math]::Round(($fpsValues | Measure-Object -Minimum).Minimum, 2) } else { $null }
                    max_fps = if ($fpsValues.Count -gt 0) { [math]::Round(($fpsValues | Measure-Object -Maximum).Maximum, 2) } else { $null }
                    avg_submit_thread_ms = (& $avgMatch 'that thread worked\s+([0-9]+\.[0-9]+)\s*ms')
                    avg_heap_sync_wait_ms = (& $avgMatch '([0-9]+\.[0-9]+)\s*waiting for the heaps'' records')
                    avg_heap_sync_total_ms = (& $avgMatch '([0-9]+\.[0-9]+)\s*ms\s*\([0-9]+\.[0-9]+\s*ms waited for\)')
                    avg_heap_pass_slots_ms = (& $avgMatch 'pass over the heap''s views\s+per frame:\s*([0-9]+\.[0-9]+)\s*ms looking at slots')
                    avg_heap_pass_close_wait_ms = (& $avgMatch '([0-9]+\.[0-9]+)\s*ms waited for at the lists'' close')
                    avg_cpu_snapshots_ms = (& $avgMatch '([0-9]+\.[0-9]+)\s*snapshots')
                    avg_cpu_shader_writes_mb = (& $avgMatch '([0-9]+\.[0-9]+)\s*MB in [0-9]+ ranges\s+of title buffers'' copies')
                    avg_guard_protect_ms = (& $avgMatch '([0-9]+\.[0-9]+)\s*ms changing protections')
                    avg_card_idle_ms = (& $avgMatch 'nothing of ours queued\s+([0-9]+\.[0-9]+)\s*ms')
                    peak_vram_local_mb = (& $maxMatch 'the card''s own:\s*budget\s+[0-9]+\s*MB,\s*in use\s+([0-9]+)\s*MB')
                    peak_vram_shared_mb = (& $maxMatch 'shared with the card:\s*budget\s+[0-9]+\s*MB,\s*in use\s+([0-9]+)\s*MB')
                    peak_windows_mb = (& $maxMatch '([0-9]+)\s*MB\s+of windows lie over')
                    peak_title_mem_mb = (& $maxMatch 'of windows lie over\s+([0-9]+)\s*MB of title memory')
                    peak_private_ram_mib = if ($memRows.Count -gt 0) { ($memRows | ForEach-Object { [int]$_.private_mib } | Measure-Object -Maximum).Maximum } else { $null }
                    peak_working_set_mib = if ($memRows.Count -gt 0) { ($memRows | ForEach-Object { [int]$_.working_set_mib } | Measure-Object -Maximum).Maximum } else { $null }
                    min_commit_headroom_mib = if ($memRows.Count -gt 0) { ($memRows | ForEach-Object { [int]$_.commit_available_mib } | Measure-Object -Minimum).Minimum } else { $null }
                    avg_cpu_percent = if ($memRows.Count -gt 0) { [math]::Round(($memRows | ForEach-Object { [double]::Parse($_.cpu_percent, $inv) } | Measure-Object -Average).Average, 1) } else { $null }
                    error_or_warn_lines = @(Get-Content -LiteralPath $errorsLog -ErrorAction SilentlyContinue).Count
                }
                $summary | ConvertTo-Json | Set-Content -LiteralPath $summaryJson -Encoding UTF8
                Write-Host "`n================ RESUMO DE DESEMPENHO E GARGALOS (v5) ================" -ForegroundColor Cyan
                $summary.GetEnumerator() | ForEach-Object { Write-Host (" {0,-28}: {1}" -f $_.Key, $_.Value) }
                Write-Host "======================================================================" -ForegroundColor Cyan
            }
        }
    }
} finally {
    Pop-Location
}
