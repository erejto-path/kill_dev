# killdev - interactive process killer and memory cleaner
# Usage: powershell -ExecutionPolicy Bypass -File ~/kill-dev-servers.ps1

# --- Helpers ---
function Get-ProcLabel($cmdLine) {
    if ($cmdLine -match '@playwright')    { return 'Playwright MCP' }
    if ($cmdLine -match '@supabase')      { return 'Supabase MCP' }
    if ($cmdLine -match 'context7')       { return 'Context7 MCP' }
    if ($cmdLine -match 'tavily')         { return 'Tavily MCP' }
    if ($cmdLine -match 'figma')          { return 'Figma MCP' }
    if ($cmdLine -match 'supergateway')   { return 'Supergateway' }
    if ($cmdLine -match 'agent-browser')  { return 'Agent Browser' }
    if ($cmdLine -match 'mcp.*server|mcp-server') { return 'MCP Server' }
    if ($cmdLine -match 'next.*dev')      { return 'Next.js dev' }
    if ($cmdLine -match 'vite')           { return 'Vite' }
    if ($cmdLine -match 'webpack')        { return 'Webpack' }
    if ($cmdLine -match 'turbo')          { return 'Turbo' }
    if ($cmdLine -match 'nodemon')        { return 'Nodemon' }
    if ($cmdLine -match 'npm.*run.*dev')  { return 'npm dev' }
    if ($cmdLine -match 'esbuild')        { return 'esbuild' }
    if ($cmdLine -match 'claude-code')        { return 'Claude Code' }
    if ($cmdLine -match 'claude-in-chrome')   { return 'Claude in Chrome' }
    if ($cmdLine -match 'chrome-native-host') { return 'Chrome Native Host' }
    return 'node'
}

function Get-MemMB($procId) {
    try {
        $p = Get-Process -Id $procId -ErrorAction Stop
        return [math]::Round($p.WorkingSet64 / 1MB, 0)
    } catch { return 0 }
}

function Kill-Procs($items, $label, $color) {
    if ($items.Count -eq 0) { return 0 }
    $freedMB = 0
    foreach ($item in $items) {
        try {
            Stop-Process -Id $item.PID -Force -ErrorAction Stop
            $freedMB += $item.MemMB
        } catch {}
    }
    $groups = $items | Group-Object { $_.Label }
    foreach ($g in $groups) {
        $groupMem = ($g.Group | ForEach-Object { $_.MemMB } | Measure-Object -Sum).Sum
        Write-Host "    x " -ForegroundColor DarkRed -NoNewline
        Write-Host "$($g.Name)" -ForegroundColor $color -NoNewline
        Write-Host " x$($g.Count) (${groupMem}MB)" -ForegroundColor DarkGray
    }
    return $freedMB
}

function Show-Group($items, $label, $color, $prefix) {
    if ($items.Count -eq 0) { return }
    $totalMem = ($items | ForEach-Object { $_.MemMB } | Measure-Object -Sum).Sum
    $groups = $items | Group-Object { $_.Label }
    foreach ($g in $groups) {
        $groupMem = ($g.Group | ForEach-Object { $_.MemMB } | Measure-Object -Sum).Sum
        Write-Host "    $prefix " -ForegroundColor $color -NoNewline
        Write-Host "$($g.Name)" -ForegroundColor $color -NoNewline
        Write-Host " x$($g.Count) (${groupMem}MB)" -ForegroundColor DarkGray
    }
}

# ============================================================
# SCAN - gather everything before showing the menu
# ============================================================

# -- Claude processes (claude.exe + chrome-native-host.exe) --
$claudeProcs = @()
$rawClaude = Get-CimInstance Win32_Process -Filter "name='claude.exe'" | Select-Object ProcessId
foreach ($rc in $rawClaude) {
    $claudeProcs += @{ PID=$rc.ProcessId; Label='Claude Code'; MemMB=(Get-MemMB $rc.ProcessId) }
}
$rawHost = Get-CimInstance Win32_Process -Filter "name='chrome-native-host.exe'" | Select-Object ProcessId
foreach ($rh in $rawHost) {
    $claudeProcs += @{ PID=$rh.ProcessId; Label='Chrome Native Host'; MemMB=(Get-MemMB $rh.ProcessId) }
}

# -- Node processes: split into dev servers, MCPs, and claude-related --
$devProcs   = @()
$mcpProcs   = @()

$nodeProcesses = Get-CimInstance Win32_Process -Filter "name='node.exe'" |
    Select-Object ProcessId, CommandLine

foreach ($proc in $nodeProcesses) {
    $cmd = $proc.CommandLine
    if (-not $cmd) { continue }

    if ($cmd -match 'claude-code|--chrome-native-host|--claude-in-chrome') {
        $claudeProcs += @{ PID=$proc.ProcessId; Label=(Get-ProcLabel $cmd); MemMB=(Get-MemMB $proc.ProcessId) }
        continue
    }

    if ($cmd -match 'playwright|supabase|supergateway|mcp-server|mcp.*server|figma|context7|tavily|agent-browser') {
        $mcpProcs += @{ PID=$proc.ProcessId; Label=(Get-ProcLabel $cmd); MemMB=(Get-MemMB $proc.ProcessId) }
        continue
    }

    if ($cmd -match 'next.*dev|npm.*run.*dev|start-server\.js|postcss\.js|webpack|vite|turbo|nodemon|ts-node.*watch|esbuild.*serve') {
        $devProcs += @{ PID=$proc.ProcessId; Label=(Get-ProcLabel $cmd); MemMB=(Get-MemMB $proc.ProcessId) }
    }
}

# -- Chrome subprocesses (renderers/GPU using >200MB) --
$chromeProcs = @()
$rawChrome = Get-CimInstance Win32_Process -Filter "name='chrome.exe'" | Select-Object ProcessId, CommandLine
foreach ($rc in $rawChrome) {
    $cmd = $rc.CommandLine
    if (-not $cmd) { continue }
    if ($cmd -notmatch '--type=') { continue }
    if ($cmd -match 'claude-in-chrome|chrome-native-host') { continue }
    $mem = Get-MemMB $rc.ProcessId
    if ($mem -gt 200) {
        $type = if ($cmd -match '--type=(\S+)') { $Matches[1] } else { 'subprocess' }
        $chromeProcs += @{ PID=$rc.ProcessId; Label="Chrome $type"; MemMB=$mem }
    }
}

# -- Totals --
$devMem    = if ($devProcs.Count -gt 0)    { ($devProcs    | ForEach-Object { $_.MemMB } | Measure-Object -Sum).Sum } else { 0 }
$mcpMem    = if ($mcpProcs.Count -gt 0)    { ($mcpProcs    | ForEach-Object { $_.MemMB } | Measure-Object -Sum).Sum } else { 0 }
$chromeMem = if ($chromeProcs.Count -gt 0) { ($chromeProcs | ForEach-Object { $_.MemMB } | Measure-Object -Sum).Sum } else { 0 }
$claudeMem = if ($claudeProcs.Count -gt 0) { ($claudeProcs | ForEach-Object { $_.MemMB } | Measure-Object -Sum).Sum } else { 0 }
$totalScannedMem = $devMem + $mcpMem + $chromeMem + $claudeMem
$totalScannedProcs = $devProcs.Count + $mcpProcs.Count + $chromeProcs.Count + $claudeProcs.Count

# -- System stats --
$os = Get-CimInstance Win32_OperatingSystem
$totalRAM_MB = [math]::Round($os.TotalVisibleMemorySize / 1024, 0)
$freeRAM_MB  = [math]::Round($os.FreePhysicalMemory / 1024, 0)
$usedRAM_MB  = $totalRAM_MB - $freeRAM_MB
$ramPct      = [math]::Round(($usedRAM_MB / $totalRAM_MB) * 100, 0)
$cpuLoad     = [math]::Round((Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average, 0)

$hasAnything = ($devProcs.Count + $mcpProcs.Count + $chromeProcs.Count + $claudeProcs.Count) -gt 0

# ============================================================
# DISPLAY - reaper + scan results
# ============================================================
$reaper = @'
                  #%%@%#
                %%%@@@@@@@
                @@::::=@@@@
                +@---=-%@*@
                :::::-=-+
                 :::::=+#+:
           =+%%=:::=#%%*===++++==-
  ::    ==++@#+++=+*++*++********#*=-
--::++:  =-=++%%++***-+**+**#%%%%%%%%%%#*=
::-=+#**+--:::*#%*%%=====:=====+*#%%%%%%%%%%#*=
:::-=*+==-:::::*%*%@+=+=++===++##%%%%%%%%%%#+++:   ::::--
::::---+=-=:::::-=++%#+******##%%%%%%%%@@@#*+==+=-=::::--+::-
 ::::+****+++-==+***%@@%#######%%%%%%%%%%#**+==-:--:::::::::-*+
  :-+*************  @@@@#%%%####%%%%%%%%@##*++=-:-:::::::::=*+
                    @@@@@###%%%%%%%%%%%%@    **+=:::::::::+**+
                    @@@@@@@%##**###%%%@@@         ==----=****
                    @@@@@@@@@@******#@@@@@            ++=++
                    @@@@@@@@@@@@@+@@@@@@@@
                     @@@@@@@@@@@@@@@@@@@@@
                     @@@@@@@@@@@@@@@@@@@@@#
                      @@%%@@@@@@ @@@@%%%@@%
                      @%##%@@@@@  @@@@@%@@@#
                      @@@%@@@@@%   @@@@@@@@@#
                       -:::-=*##   @@#=-::--::
                     :::-:-=++*+     ::::::::::
                    ::-=:-+++***      ::-*-=+=+=
'@

Write-Host ""
$reaperColor = if ($hasAnything) { 'Red' } else { 'Green' }
foreach ($line in $reaper -split "`n") {
    Write-Host "  $line" -ForegroundColor $reaperColor
}
Write-Host ""
$title = if ($hasAnything) { 'K I L L D E V' } else { 'ALL CLEAR' }
Write-Host "                    $title" -ForegroundColor $reaperColor
Write-Host ""

# -- System stats bar --
$ramBarLen = 30
$ramFilled = [math]::Round($ramPct / 100 * $ramBarLen, 0)
$ramEmpty  = $ramBarLen - $ramFilled
$ramBar    = ('=' * $ramFilled) + ('-' * $ramEmpty)
$ramColor  = if ($ramPct -gt 85) { 'Red' } elseif ($ramPct -gt 60) { 'Yellow' } else { 'Green' }
$cpuColor  = if ($cpuLoad -gt 85) { 'Red' } elseif ($cpuLoad -gt 60) { 'Yellow' } else { 'Green' }

Write-Host "  System:" -ForegroundColor White
Write-Host "  RAM  [" -NoNewline -ForegroundColor DarkGray
Write-Host "$ramBar" -NoNewline -ForegroundColor $ramColor
Write-Host "] " -NoNewline -ForegroundColor DarkGray
Write-Host "${usedRAM_MB}MB / ${totalRAM_MB}MB (${ramPct}%)" -ForegroundColor $ramColor
Write-Host "  CPU  " -NoNewline -ForegroundColor DarkGray
Write-Host "${cpuLoad}%" -ForegroundColor $cpuColor
Write-Host ""

# -- Top 5 memory hogs --
Write-Host "  Top memory hogs:" -ForegroundColor White
$topProcs = Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 5
foreach ($tp in $topProcs) {
    $tpMem = [math]::Round($tp.WorkingSet64 / 1MB, 0)
    $tpName = $tp.ProcessName
    Write-Host "    " -NoNewline
    Write-Host ("{0,-24}" -f $tpName) -ForegroundColor DarkGray -NoNewline
    Write-Host "${tpMem}MB" -ForegroundColor DarkGray
}
Write-Host ""

# -- Show what was found --
Write-Host "  Scan results:" -NoNewline -ForegroundColor White
Write-Host "  ${totalScannedProcs} processes  ${totalScannedMem}MB" -ForegroundColor DarkGray
Write-Host ""

if ($devProcs.Count -gt 0) {
    Write-Host "  [1] Dev servers   $($devProcs.Count) processes  ${devMem}MB" -ForegroundColor Green
    Show-Group $devProcs "Dev" "Green" ">"
}
if ($mcpProcs.Count -gt 0) {
    Write-Host "  [2] MCP servers   $($mcpProcs.Count) processes  ${mcpMem}MB" -ForegroundColor Magenta
    Show-Group $mcpProcs "MCP" "Magenta" ">"
}
if ($chromeProcs.Count -gt 0) {
    Write-Host "  [3] Chrome hogs   $($chromeProcs.Count) processes  ${chromeMem}MB" -ForegroundColor Yellow
    Show-Group $chromeProcs "Chrome" "Yellow" ">"
}
if ($claudeProcs.Count -gt 0) {
    Write-Host "  [4] Claude Code   $($claudeProcs.Count) processes  ${claudeMem}MB" -ForegroundColor Cyan
    Show-Group $claudeProcs "Claude" "Cyan" "~"
}

if (-not $hasAnything) {
    Write-Host "  Nothing to clean up - system looks good." -ForegroundColor DarkGray
    Write-Host ""
    exit
}

# ============================================================
# MENU - interactive loop, pick multiple
# ============================================================
$memBefore = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
$totalFreed = 0

# Track what's available to kill
$available = @{}
if ($devProcs.Count -gt 0)    { $available['1'] = $true }
if ($mcpProcs.Count -gt 0)    { $available['2'] = $true }
if ($chromeProcs.Count -gt 0) { $available['3'] = $true }
if ($claudeProcs.Count -gt 0) { $available['4'] = $true }

function Show-Menu($avail) {
    Write-Host ""
    Write-Host "  ----------------------------------------" -ForegroundColor DarkGray
    if (($avail.ContainsKey('1') -or $avail.ContainsKey('2') -or $avail.ContainsKey('3'))) {
        Write-Host "  [A] Nuke it all" -NoNewline; Write-Host " (dev + MCP + Chrome)" -ForegroundColor DarkGray
    }
    if ($avail.ContainsKey('1')) { Write-Host "  [1] Kill dev servers" -ForegroundColor Green }
    if ($avail.ContainsKey('2')) { Write-Host "  [2] Kill MCP servers" -ForegroundColor Magenta }
    if ($avail.ContainsKey('3')) { Write-Host "  [3] Kill Chrome hogs" -ForegroundColor Yellow }
    if ($avail.ContainsKey('4')) {
        Write-Host "  [4] Kill Claude Code" -ForegroundColor Cyan -NoNewline
        Write-Host " (desktop app + MCP hosts)" -ForegroundColor DarkGray
    }
    Write-Host "  [Q] Done" -ForegroundColor DarkGray
    Write-Host "  ----------------------------------------" -ForegroundColor DarkGray
    Write-Host ""
}

while ($available.Count -gt 0) {
    Show-Menu $available
    Write-Host "  Choose: " -ForegroundColor White -NoNewline
    $choice = Read-Host
    $ch = $choice.ToUpper()

    if ($ch -eq 'Q') { break }

    if ($ch -eq 'A') {
        Write-Host ""
        if ($available.ContainsKey('1')) {
            Write-Host "  Killing dev servers..." -ForegroundColor Green
            $totalFreed += Kill-Procs $devProcs "Dev Servers" "Green"
            $available.Remove('1')
        }
        if ($available.ContainsKey('2')) {
            Write-Host "  Killing MCP servers..." -ForegroundColor Magenta
            $totalFreed += Kill-Procs $mcpProcs "MCP Servers" "Magenta"
            $available.Remove('2')
        }
        if ($available.ContainsKey('3')) {
            Write-Host "  Killing Chrome hogs..." -ForegroundColor Yellow
            $totalFreed += Kill-Procs $chromeProcs "Chrome" "Yellow"
            $available.Remove('3')
        }
        if ($available.ContainsKey('4')) {
            Write-Host "  Killing Claude Code..." -ForegroundColor Cyan
            $totalFreed += Kill-Procs $claudeProcs "Claude" "Cyan"
            $available.Remove('4')
        }
        break
    }

    if (-not $available.ContainsKey($ch)) {
        if ($ch -in @('1','2','3','4')) {
            Write-Host "  Already killed." -ForegroundColor DarkGray
        } else {
            Write-Host "  Invalid choice." -ForegroundColor Red
        }
        continue
    }

    Write-Host ""
    switch ($ch) {
        '1' {
            Write-Host "  Killing dev servers..." -ForegroundColor Green
            $totalFreed += Kill-Procs $devProcs "Dev Servers" "Green"
            $available.Remove('1')
        }
        '2' {
            Write-Host "  Killing MCP servers..." -ForegroundColor Magenta
            $totalFreed += Kill-Procs $mcpProcs "MCP Servers" "Magenta"
            $available.Remove('2')
        }
        '3' {
            Write-Host "  Killing Chrome hogs..." -ForegroundColor Yellow
            $totalFreed += Kill-Procs $chromeProcs "Chrome" "Yellow"
            $available.Remove('3')
        }
        '4' {
            Write-Host "  Killing Claude Code..." -ForegroundColor Cyan
            $totalFreed += Kill-Procs $claudeProcs "Claude" "Cyan"
            $available.Remove('4')
        }
    }
}

# -- Flush memory --
try {
    $sysinternalsPath = "$env:LOCALAPPDATA\Microsoft\WinGet\Links\RAMMap.exe"
    if (Test-Path $sysinternalsPath) {
        Start-Process $sysinternalsPath -ArgumentList '-Ew' -WindowStyle Hidden -Wait -ErrorAction Stop
    }
} catch {}
[System.GC]::Collect()
[System.GC]::WaitForPendingFinalizers()

Start-Sleep -Milliseconds 500
$memAfter = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
$freedMB  = [math]::Round(($memAfter - $memBefore) / 1024, 0)

Write-Host ""
if ($freedMB -gt 0) {
    Write-Host "  Freed ~${freedMB}MB of RAM" -ForegroundColor White
}
Write-Host "  Done." -ForegroundColor Green
Write-Host ""
