# One process, one sample a second. Task Manager uses the same counter and pace.
# GPU is collected beside that loop so a slow GPU query does not hold the CPU number.
$ErrorActionPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class MeterMemory {
    [StructLayout(LayoutKind.Sequential)]
    public struct Status {
        public uint length, load;
        public ulong total, avail, totalPage, availPage, totalVirt, availVirt, availExt;
    }
    [DllImport("kernel32.dll")]
    public static extern bool GlobalMemoryStatusEx(ref Status status);
}
"@

function Get-RamKb {
    $status = New-Object MeterMemory+Status
    $status.length = [uint32][Runtime.InteropServices.Marshal]::SizeOf($status)
    if (-not [MeterMemory]::GlobalMemoryStatusEx([ref]$status)) {
        return @("0", "0")
    }
    $total = [int64]($status.total / 1024)
    $avail = [int64]($status.avail / 1024)
    $used = $total - $avail
    if ($used -lt 0) { $used = 0 }
    return @([string]$used, [string]$total)
}

function Read-Gpu {
    $sum = $null
    try {
        $gpu = Get-Counter "\GPU Engine(*)\Utilization Percentage" -ErrorAction Stop
        $sum = ($gpu.CounterSamples | Where-Object { $_.InstanceName -match "engtype_3d" } | Measure-Object -Property CookedValue -Sum).Sum
    } catch { }
    if ($null -eq $sum) { return "--" }
    if ($sum -gt 100) { $sum = 100 }
    if ($sum -lt 0) { $sum = 0 }
    return [string][math]::Round($sum, 0, [MidpointRounding]::AwayFromZero)
}

$stdout = [Console]::OpenStandardOutput()
$previous = $null
$gpuText = "--"
$nextGpu = [datetime]::MinValue

while ($true) {
    $tick = [Diagnostics.Stopwatch]::StartNew()
    $sample = Get-CimInstance -ClassName Win32_PerfRawData_Counters_ProcessorInformation -Filter "Name='_Total'"
    $cpuText = "--"
    if ($null -ne $previous -and $null -ne $sample) {
        $idle = [double]$sample.PercentProcessorTime - [double]$previous.PercentProcessorTime
        $elapsed = [double]$sample.Timestamp_Sys100NS - [double]$previous.Timestamp_Sys100NS
        if ($elapsed -gt 0) {
            $pct = 100.0 * (1.0 - ($idle / $elapsed))
            if ($pct -lt 0) { $pct = 0 }
            if ($pct -gt 100) { $pct = 100 }
            $cpuText = [string][math]::Round($pct, 0, [MidpointRounding]::AwayFromZero)
        }
    }
    $previous = $sample
    $ram = Get-RamKb

    # Publish CPU and RAM before the GPU query. That counter can sit for
    # several seconds, and doing it first left the pills stuck at "--".
    $line = "{0} {1} {2} {3}`n" -f $cpuText, $ram[0], $ram[1], $gpuText
    $bytes = [Text.Encoding]::ASCII.GetBytes($line)
    $stdout.Write($bytes, 0, $bytes.Length)
    $stdout.Flush()
    if ($cpuText -ne "--" -and [datetime]::UtcNow -ge $nextGpu) {
        $gpuText = Read-Gpu
        $nextGpu = [datetime]::UtcNow.AddSeconds(5)
    }
    $remaining = 1000 - $tick.ElapsedMilliseconds
    if ($remaining -gt 20) { Start-Sleep -Milliseconds $remaining }
}
