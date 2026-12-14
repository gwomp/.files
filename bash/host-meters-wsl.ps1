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

function Start-GpuSample {
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        $ErrorActionPreference = "SilentlyContinue"
        $sum = $null
        try {
            $gpu = Get-Counter "\GPU Engine(*)\Utilization Percentage" -ErrorAction Stop
            $sum = ($gpu.CounterSamples | Where-Object { $_.InstanceName -match "engtype_3d" } | Measure-Object -Property CookedValue -Sum).Sum
        } catch { }
        if ($null -eq $sum) { return "--" }
        if ($sum -gt 100) { $sum = 100 }
        if ($sum -lt 0) { $sum = 0 }
        return [string][math]::Round($sum, 0, [MidpointRounding]::AwayFromZero)
    })
    return @{ Ps = $ps; Handle = $ps.BeginInvoke() }
}

$stdout = [Console]::OpenStandardOutput()
$previous = $null
$gpuText = "--"
$nextGpu = [datetime]::MinValue
$gpuPs = $null
$gpuHandle = $null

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

    if ($null -ne $gpuHandle -and $gpuHandle.IsCompleted) {
        $result = @($gpuPs.EndInvoke($gpuHandle))
        if ($result.Count -gt 0 -and $result[-1]) { $gpuText = [string]$result[-1] }
        $gpuPs.Dispose()
        $gpuPs = $null
        $gpuHandle = $null
        $nextGpu = [datetime]::UtcNow.AddSeconds(5)
    }
    if ($null -eq $gpuHandle -and [datetime]::UtcNow -ge $nextGpu) {
        try {
            $started = Start-GpuSample
            $gpuPs = $started.Ps
            $gpuHandle = $started.Handle
        } catch { }
    }

    $line = "{0} {1} {2} {3}`n" -f $cpuText, $ram[0], $ram[1], $gpuText
    $bytes = [Text.Encoding]::ASCII.GetBytes($line)
    $stdout.Write($bytes, 0, $bytes.Length)
    $stdout.Flush()
    $remaining = 1000 - $tick.ElapsedMilliseconds
    if ($remaining -gt 20) { Start-Sleep -Milliseconds $remaining }
}
