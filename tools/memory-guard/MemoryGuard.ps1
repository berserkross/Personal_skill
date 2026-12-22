<#
.SYNOPSIS
  Read-only Windows memory and workload pressure probe.
.DESCRIPTION
  Reads physical memory through .NET ComputerInfo, falls back to CIM, and
  optionally reports GPU memory through nvidia-smi. It never changes settings,
  writes files, or stops processes. Unknown readings stay unknown.
.PARAMETER ClaudePattern
  Regex matched against Claude-related process name, path, or command line.
.PARAMETER DshPattern
  Regex matched against the process name, path, or command line for DSH.
.PARAMETER DtPattern
  Regex matched against the process name, path, or command line for DT.
#>
[CmdletBinding()]
param(
    [string]$ClaudePattern = '(?i)claude(?:\.exe)?|stream-json',
    [string]$DshPattern = '(?i)deepseek-harness',
    [string]$DtPattern = '(?i)deeptutor',
    [double]$RamWarnGiB = 2.5,
    [int]$ClaudeWarnCount = 4,
    [double]$GpuWarnPercent = 85,
    [switch]$SkipGpu
)

function Get-PhysicalMemoryBytes {
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction Stop
        $computer = New-Object Microsoft.VisualBasic.Devices.ComputerInfo -ErrorAction Stop
        $total = [long]$computer.TotalPhysicalMemory
        $free = [long]$computer.AvailablePhysicalMemory
        if ($total -gt 0 -and $free -ge 0 -and $free -le $total) {
            return @{ Total = $total; Free = $free; Source = 'ComputerInfo' }
        }
    } catch { }

    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $totalKiB = [long]$os.TotalVisibleMemorySize
        $freeKiB = [long]$os.FreePhysicalMemory
        if ($totalKiB -gt 0 -and $freeKiB -ge 0 -and $freeKiB -le $totalKiB) {
            return @{ Total = $totalKiB * 1KB; Free = $freeKiB * 1KB; Source = 'CIM' }
        }
    } catch { }

    return $null
}

function Get-ProcessGroupCount {
    param([object[]]$Processes, [string]$Pattern)
    return @($Processes | Where-Object {
        $haystack = @($_.Name, $_.ExecutablePath, $_.CommandLine) -join ' '
        $haystack -match $Pattern
    }).Count
}

$ram = Get-PhysicalMemoryBytes
if ($null -ne $ram) {
    $totalGiB = [math]::Round($ram.Total / 1GB, 1)
    $freeGiB = [math]::Round($ram.Free / 1GB, 2)
    $loadPercent = [math]::Round(100 * (1 - $ram.Free / $ram.Total))
    Write-Output ("RAM: {0} GiB total, {1} GiB available, {2}% in use (source: {3})" -f $totalGiB, $freeGiB, $loadPercent, $ram.Source)
} else {
    $freeGiB = $null
    Write-Output 'RAM: unknown (Windows memory APIs unavailable or returned invalid data)'
}

$claudeCount = $null
try {
    $processes = @(Get-CimInstance -ClassName Win32_Process -ErrorAction Stop)
    if ($processes.ProcessId -notcontains 4) { throw 'System process is not visible' }
    $claudeCount = Get-ProcessGroupCount -Processes $processes -Pattern $ClaudePattern
    $dshCount = Get-ProcessGroupCount -Processes $processes -Pattern $DshPattern
    $dtCount = Get-ProcessGroupCount -Processes $processes -Pattern $DtPattern
    Write-Output ("AI process matches: Claude={0} DSH={1} DT={2}" -f $claudeCount, $dshCount, $dtCount)
} catch {
    Write-Output 'AI process matches: unknown (process visibility unavailable or limited)'
}

$gpuPercent = $null
if (-not $SkipGpu) {
    try {
        $nvidia = Get-Command nvidia-smi.exe -ErrorAction Stop
        $gpuLine = & $nvidia.Source --query-gpu=memory.used,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1
        if ($gpuLine -match '^\s*(\d+)\s*,\s*(\d+)\s*$' -and [long]$Matches[2] -gt 0) {
            $usedMiB = [long]$Matches[1]
            $totalMiB = [long]$Matches[2]
            $gpuPercent = 100 * $usedMiB / $totalMiB
            Write-Output ("GPU: {0} / {1} MiB ({2}%)" -f $usedMiB, $totalMiB, [math]::Round($gpuPercent, 1))
        } else {
            Write-Output 'GPU: unavailable or returned invalid data'
        }
    } catch {
        Write-Output 'GPU: nvidia-smi unavailable'
    }
} else {
    Write-Output 'GPU: skipped by request'
}

$warnings = @()
if ($null -ne $ram -and $ram.Free -lt ($RamWarnGiB * 1GB)) { $warnings += "available RAM below $RamWarnGiB GiB" }
if ($null -ne $claudeCount -and $claudeCount -ge $ClaudeWarnCount) { $warnings += "Claude matches >= $ClaudeWarnCount" }
if ($null -ne $gpuPercent -and $gpuPercent -ge $GpuWarnPercent) { $warnings += "GPU memory >= $GpuWarnPercent%" }

if ($warnings.Count -gt 0) {
    Write-Output ("WARNING: {0}" -f ($warnings -join '; '))
} elseif ($null -eq $ram -or $null -eq $claudeCount -or ($null -eq $gpuPercent -and -not $SkipGpu)) {
    Write-Output 'PARTIAL: no measured threshold crossed; one or more readings are unavailable'
} else {
    Write-Output 'OK: no configured pressure threshold crossed'
}

