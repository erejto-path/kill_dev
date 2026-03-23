# killdev

> **Windows only** — requires PowerShell and WMI (`Win32_Process`, `Win32_OperatingSystem`).

Interactive process killer for cleaning up dev servers, MCP servers, Chrome memory hogs, and Claude Code processes.

```
                  #%%@%#
                %%%@@@@@@@
                @@::::=@@@@

              K I L L D E V
```

## What it does

Scans for and lets you selectively kill:

| Key | Category | What it finds |
|-----|----------|---------------|
| `1` | Dev servers | Next.js, Vite, Webpack, Turbo, Nodemon, esbuild, npm dev |
| `2` | MCP servers | Playwright, Supabase, Context7, Tavily, Figma, Supergateway |
| `3` | Chrome hogs | Chrome subprocesses (renderer/GPU) using >200MB each |
| `4` | Claude Code | claude.exe, chrome-native-host.exe, claude-code node processes |
| `A` | Nuke all | Kills everything above in one shot |

Also shows:
- System RAM and CPU usage with a color-coded bar
- Top 5 memory hogs on your system
- Total process count and memory for each category
- Actual RAM freed after cleanup (measured, not estimated)

If [RAMMap](https://learn.microsoft.com/en-us/sysinternals/downloads/rammap) is installed, it flushes standby memory too.

## Setup

### 1. Place the script

Copy `kill-dev-servers.ps1` to your home directory:

```powershell
Copy-Item kill-dev-servers.ps1 ~\kill-dev-servers.ps1
```

### 2. Add the `killdev` alias to your PowerShell profile

Add this function to your PowerShell profile so you can type `killdev` from anywhere:

```powershell
function killdev {
    powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\kill-dev-servers.ps1"
}
```

To edit your profile:
```powershell
notepad $PROFILE
```

If the file doesn't exist yet:
```powershell
New-Item -Path $PROFILE -ItemType File -Force
notepad $PROFILE
```

> **Note:** On Windows you may have two profile locations — one for Windows PowerShell 5 (`Documents\WindowsPowerShell\`) and one for PowerShell 7+ (`Documents\PowerShell\`). Add the function to whichever you use, or both.

### 3. Reload your profile

```powershell
. $PROFILE
```

### 4. (Optional) Install RAMMap for memory flushing

```powershell
winget install Sysinternals.RAMMap
```

This lets killdev flush the Windows standby memory cache after killing processes, freeing more RAM than process termination alone.

## Usage

```powershell
killdev
```

That's it. Pick a number, it kills the processes, tells you how much RAM was freed.

## How it works

1. Queries `Win32_Process` for `node.exe`, `chrome.exe`, `claude.exe`, and `chrome-native-host.exe`
2. Classifies each by its command line into dev/MCP/Chrome/Claude buckets
3. Shows system stats: RAM bar, CPU load, top 5 memory hogs
4. Shows an interactive menu — pick categories to kill, or `A` for all
5. Measures actual free RAM before and after to report real savings
6. Optionally runs RAMMap to flush standby cache

## License

MIT
