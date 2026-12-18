<#
  Elden Ring death counter for OBS.

  Reads the character's death count from the running game (the same value the
  Grand Archives Cheat Engine table shows as Hero > GameData > Death Num) and
  writes it to deaths.txt next to this script whenever it changes.

  The game must run WITHOUT Easy Anti-Cheat (eldenring.exe directly, or ME3),
  otherwise Windows refuses to let this script read the game's memory.

  Finding the value: GameDataMan is located by searching the game's code for a
  byte pattern (taken from the Grand Archives table), so it should survive most
  game patches. Death count = [GameDataMan] + 0x94.

  Options:
    -Prefix "Deaths: "   text written before the number (default: skull emoji U+2620 and a space)
    -Interval 500        how often to check, in milliseconds (default: 500)
    -OutFile <path>      where to write the count (default: deaths.txt here)

  Only one counter runs at a time. Messages also go to deaths.log next to this script.
#>
param(
    [string]$Prefix = "$([char]0x2620) ",
    [int]$Interval = 500,
    [string]$OutFile = (Join-Path $PSScriptRoot "deaths.txt")
)

$ErrorActionPreference = "Stop"
$logFile = Join-Path $PSScriptRoot "deaths.log"

function Write-Log([string]$message) {
    $line = "{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $message
    Write-Host $line
    try {
        # Keep the log small: past 1 MB, the old part moves to deaths.log.old.
        $info = New-Object IO.FileInfo $logFile
        if ($info.Exists -and $info.Length -gt 1MB) { Move-Item -LiteralPath $logFile -Destination "$logFile.old" -Force }
        [IO.File]::AppendAllText($logFile, "$line`r`n")
    } catch { }
}

# Only one counter at a time, so starting it twice does not run two copies.
$mutex = New-Object Threading.Mutex($false, "Local\EldenRingDeathCounter")
try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) {
    Write-Log "The death counter is already running. Not starting a second one."
    exit 1
}

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class ErMem {
    const uint PROCESS_VM_READ = 0x0010;
    const uint PROCESS_QUERY_INFORMATION = 0x0400;
    const uint MEM_COMMIT = 0x1000;
    const uint PAGE_GUARD = 0x100;
    const uint PAGE_NOACCESS = 0x01;

    [StructLayout(LayoutKind.Sequential)]
    struct MEMORY_BASIC_INFORMATION {
        public IntPtr BaseAddress; public IntPtr AllocationBase; public uint AllocationProtect;
        public uint __alignment1; public IntPtr RegionSize; public uint State; public uint Protect;
        public uint Type; public uint __alignment2;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, IntPtr size, out IntPtr read);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr VirtualQueryEx(IntPtr h, IntPtr addr, out MEMORY_BASIC_INFORMATION info, IntPtr len);

    public static IntPtr Open(int pid) {
        IntPtr h = OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_INFORMATION, false, pid);
        if (h == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        return h;
    }

    public static byte[] Read(IntPtr h, long addr, int size) {
        byte[] buf = new byte[size]; IntPtr n;
        if (!ReadProcessMemory(h, new IntPtr(addr), buf, new IntPtr(size), out n) || n.ToInt64() != size) return null;
        return buf;
    }

    [DllImport("psapi.dll", CharSet = CharSet.Unicode)]
    static extern uint GetMappedFileNameW(IntPtr h, IntPtr addr, System.Text.StringBuilder name, uint size);

    // Find eldenring.exe's image in memory by walking the address space.
    // Returns { base, size }, or null. Does not need the module list, which
    // Windows may refuse to give out.
    public static long[] FindImage(IntPtr h, string exeName) {
        long addr = 0, imgBase = 0, imgEnd = 0;
        int size = Marshal.SizeOf(typeof(MEMORY_BASIC_INFORMATION));
        MEMORY_BASIC_INFORMATION mbi;
        while (VirtualQueryEx(h, new IntPtr(addr), out mbi, new IntPtr(size)) != IntPtr.Zero) {
            long rBase = mbi.BaseAddress.ToInt64(), rEnd = rBase + mbi.RegionSize.ToInt64();
            long alloc = mbi.AllocationBase.ToInt64();
            if (imgBase == 0) {
                if (mbi.Type == 0x1000000) { // MEM_IMAGE
                    var sb = new System.Text.StringBuilder(1024);
                    if (GetMappedFileNameW(h, mbi.BaseAddress, sb, 1024) > 0 &&
                        sb.ToString().ToLowerInvariant().EndsWith("\\" + exeName)) {
                        imgBase = alloc; imgEnd = rEnd;
                    }
                }
            } else if (alloc == imgBase) {
                imgEnd = rEnd;
            } else {
                break;
            }
            if (rEnd <= addr) break;
            addr = rEnd;
        }
        return imgBase == 0 ? null : new long[] { imgBase, imgEnd - imgBase };
    }

    // Search [start, start+length) for pattern; mask[i] == false means wildcard.
    // Returns the address of the first match, or 0.
    public static long Scan(IntPtr h, long start, long length, byte[] pattern, bool[] mask) {
        long end = start + length, addr = start;
        int size = Marshal.SizeOf(typeof(MEMORY_BASIC_INFORMATION));
        while (addr < end) {
            MEMORY_BASIC_INFORMATION mbi;
            if (VirtualQueryEx(h, new IntPtr(addr), out mbi, new IntPtr(size)) == IntPtr.Zero) break;
            long rBase = mbi.BaseAddress.ToInt64(), rEnd = rBase + mbi.RegionSize.ToInt64();
            if (rEnd > end) rEnd = end;
            if (mbi.State == MEM_COMMIT && (mbi.Protect & PAGE_GUARD) == 0 && (mbi.Protect & PAGE_NOACCESS) == 0) {
                const int chunk = 16 * 1024 * 1024;
                for (long c = Math.Max(rBase, addr); c < rEnd; c += chunk - pattern.Length) {
                    int len = (int)Math.Min(chunk, rEnd - c);
                    if (len < pattern.Length) break;
                    byte[] buf = Read(h, c, len);
                    if (buf == null) continue;
                    for (int i = 0; i <= len - pattern.Length; i++) {
                        int j = 0;
                        while (j < pattern.Length && (!mask[j] || buf[i + j] == pattern[j])) j++;
                        if (j == pattern.Length) return c + i;
                    }
                    if (c + len >= rEnd) break;
                }
            }
            addr = rEnd;
        }
        return 0;
    }
}
"@

# GameDataMan pattern from The Grand Archives table: 48 8B 05 ?? ?? ?? ?? 48 85 C0 74 05 48 8B 40 58 C3 C3
$patternText = "48 8B 05 ?? ?? ?? ?? 48 85 C0 74 05 48 8B 40 58 C3 C3"
$tokens  = $patternText -split " "
$pattern = [byte[]]($tokens | ForEach-Object { if ($_ -eq "??") { 0 } else { [Convert]::ToByte($_, 16) } })
$mask    = [bool[]]($tokens | ForEach-Object { $_ -ne "??" })
$deathOffset = 0x94

function Write-Count([string]$text) {
    # Write to a temp file and swap it in, so OBS never reads a half-written file.
    $tmp = "$OutFile.tmp"
    [IO.File]::WriteAllText($tmp, $text, (New-Object Text.UTF8Encoding $false))
    Move-Item -LiteralPath $tmp -Destination $OutFile -Force
}

Write-Log "Elden Ring death counter started. Writing to: $OutFile"

$last = $null
while ($true) {
    $proc = Get-Process -Name eldenring -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $proc) {
        Write-Log "Waiting for Elden Ring to start..."
        while (-not ($proc = Get-Process -Name eldenring -ErrorAction SilentlyContinue | Select-Object -First 1)) {
            Start-Sleep -Seconds 2
        }
    }

    try {
        $handle = [ErMem]::Open($proc.Id)
    } catch {
        Write-Log "Cannot read the game's memory: $($_.Exception.Message)"
        Write-Log "Is Easy Anti-Cheat running? Start the game with eldenring.exe or ME3, not through Steam."
        Start-Sleep -Seconds 10
        continue
    }

    try {
        # The game unpacks itself after starting, so retry the search for a while.
        $static = 0
        Write-Log "Found Elden Ring (PID $($proc.Id)), searching for the death counter..."
        while (-not $proc.HasExited -and $static -eq 0) {
            $image = [ErMem]::FindImage($handle, "eldenring.exe")
            if (-not $image) { throw "could not locate eldenring.exe in memory" }
            if (-not [ErMem]::Read($handle, $image[0], 2)) {
                if (Get-Process -Name EasyAntiCheat_EOS -ErrorAction SilentlyContinue) {
                    throw "Easy Anti-Cheat is running and blocks reading the game. Close the game and start it with eldenring.exe or ME3, not through Steam"
                }
                throw "Windows denied reading the game's memory"
            }
            $hit = [ErMem]::Scan($handle, $image[0], $image[1], $pattern, $mask)
            if ($hit -ne 0) {
                $rel = [BitConverter]::ToInt32([ErMem]::Read($handle, $hit + 3, 4), 0)
                $static = $hit + 7 + $rel
            } else {
                Start-Sleep -Seconds 3
            }
        }
        if ($static -ne 0) { Write-Log ("Found it. Reading deaths from [0x{0:X}]+0x94" -f $static) }

        while (-not $proc.HasExited) {
            $ptrBytes = [ErMem]::Read($handle, $static, 8)
            if ($ptrBytes) {
                $ptr = [BitConverter]::ToInt64($ptrBytes, 0)
                if ($ptr -ne 0) {
                    $valBytes = [ErMem]::Read($handle, $ptr + $deathOffset, 4)
                    if ($valBytes) {
                        $deaths = [BitConverter]::ToUInt32($valBytes, 0)
                        if ($deaths -ne $last) {
                            Write-Count "$Prefix$deaths"
                            Write-Log "Deaths: $deaths"
                            $last = $deaths
                        }
                    }
                }
            }
            Start-Sleep -Milliseconds $Interval
        }
        Write-Log "Elden Ring closed. Keeping the last count in the file."
    } catch {
        Write-Log "Error: $($_.Exception.Message). Retrying in 15 seconds..."
        Start-Sleep -Seconds 15
    } finally {
        [void][ErMem]::CloseHandle($handle)
    }
}
