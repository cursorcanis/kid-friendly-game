<#
Driver for the Isometric ARPG Godot project.

Gives an agent a programmatic handle on the running game: launch it detached,
screenshot it, click into it, stop it. Windows-native — there is no xvfb here
and Godot renders through OpenGL, which breaks the obvious capture paths (see
SKILL.md Gotchas).

  ./driver.ps1 launch                 # start detached, wait for the window
  ./driver.ps1 shot  -Out shot.png    # screenshot the whole virtual desktop
  ./driver.ps1 click -X 640 -Y 360    # click, client-area coords
  ./driver.ps1 press -X 120 -Y 200    # a drag is press -> move -> release,
  ./driver.ps1 move  -X 300 -Y 260    # as three commands so a shot can be
  ./driver.ps1 release -X 300 -Y 260  # taken mid-flight with the button down
  ./driver.ps1 hud                    # is it alive? pid + uptime
  ./driver.ps1 stop
  ./driver.ps1 watch -Seconds 10      # log every mouse event on the desktop
  ./driver.ps1 smoke -Out shot.png    # launch -> shot -> click -> shot -> stop

State (the pid) lives in $env:TEMP\arpg_driver_pid.txt so each invocation is a
separate process.
#>
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet("launch", "shot", "click", "press", "move", "release", "key", "hud", "stop", "smoke", "watch")]
    [string]$Command,

    [string]$Out = "",
    [int]$X = 0,
    [int]$Y = 0,

    # Extra user arguments for the game itself, passed after `--`. The main
    # scene is the menu now, so `-GameArgs "--skip-menu"` is how you land
    # straight in the save without having to click Continue -- which matters
    # because synthetic clicks on this machine are not reliable enough to be a
    # precondition for every screenshot.
    [string]$GameArgs = "",

    # A scene to open instead of the main menu, e.g. res://tools/walk_show.tscn.
    [string]$Scene = "",

    # Key to send with the `key` command, by name: escape, f, m, i, c, q, f5.
    # Sent as a scancode, because Godot's InputEventKey matches on
    # physical_keycode -- see SKILL.md Gotchas.
    [string]$Key = "",

    # How long the mouse button is held down. Must exceed one 60 Hz physics
    # tick or the click is dropped entirely -- see SKILL.md Gotchas.
    [int]$HoldMs = 150,

    # Save the whole virtual desktop instead of just the game's client area.
    # Useful when diagnosing the capture itself rather than the game.
    [switch]$NoCrop,

    # Leave the cursor and the foreground window alone during `shot`. Needed
    # only for a capture taken mid-gesture: the default parks the pointer
    # outside the window and re-focuses, which would end the drag being
    # photographed. Safe here because a press has already foregrounded it.
    [switch]$KeepCursor,

    # How long `watch` listens for.
    [int]$Seconds = 10,

    [string]$ProjectRoot = ""
)

$ErrorActionPreference = "Stop"
$PidFile = Join-Path $env:TEMP "arpg_driver_pid.txt"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class ArpgWin {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
    public static readonly IntPtr HWND_NOTOPMOST = new IntPtr(-2);
    public const uint SWP_NOSIZE = 0x0001, SWP_NOMOVE = 0x0002, SWP_SHOWWINDOW = 0x0040;
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, IntPtr e);
    public const uint LEFTDOWN = 0x0002, LEFTUP = 0x0004;
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
    [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
    public const uint KEYEVENTF_SCANCODE = 0x0008, KEYEVENTF_KEYUP = 0x0002;
    public const uint MAPVK_VK_TO_VSC = 0;

    public delegate bool EnumProc(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);

    // The game window cannot be found by title -- Godot leaves it empty here --
    // nor by Process.MainWindowHandle, which returns the console of the .cmd
    // shim. Enumerate instead and keep the first visible, non-degenerate window
    // owned by any of `pids`.
    public static long FindWindow(long[] pids) {
        long found = 0;
        var want = new HashSet<uint>();
        foreach (long p in pids) { want.Add((uint)p); }
        EnumWindows((h, l) => {
            uint pid; GetWindowThreadProcessId(h, out pid);
            if (!want.Contains(pid)) { return true; }
            if (!IsWindowVisible(h)) { return true; }
            RECT c; GetClientRect(h, out c);
            if (c.R - c.L <= 0 || c.B - c.T <= 0) { return true; }
            found = (long)h;
            return false;
        }, IntPtr.Zero);
        return found;
    }
}

// Low-level mouse hook for `watch`. WH_MOUSE_LL sees every mouse event the OS
// delivers to the desktop, from any source, and its flags say whether the
// event was injected (SendInput/mouse_event) or came off real hardware. That
// is the one fact a cursor poll cannot give: it separates "a device or a
// person" from "some program" without guessing.
public class ArpgHook {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct MSLL {
        public POINT pt; public uint mouseData; public uint flags; public uint time; public IntPtr extra;
    }
    [StructLayout(LayoutKind.Sequential)] public struct MSG {
        public IntPtr h; public uint msg; public IntPtr w; public IntPtr l; public uint time; public POINT pt;
    }
    public delegate IntPtr HookProc(int code, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern IntPtr SetWindowsHookEx(int id, HookProc p, IntPtr mod, uint tid);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int c, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern bool PeekMessage(out MSG m, IntPtr h, uint a, uint b, uint rm);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint f);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
    [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string n);

    static HookProc keep;   // the delegate must outlive the hook or the GC eats it
    static List<string> log;
    static string sink;     // appended to per line, so a killed watcher still leaves its log
    static void Add(string line) {
        log.Add(line);
        if (sink != null) { System.IO.File.AppendAllText(sink, line + Environment.NewLine); }
    }
    static string Ts() { return DateTime.UtcNow.ToString("HH:mm:ss.fff"); }
    static string Owner(IntPtr h) {
        if (h == IntPtr.Zero) { return "none"; }
        uint pid; GetWindowThreadProcessId(GetAncestor(h, 2), out pid);
        string name = "?";
        try { name = System.Diagnostics.Process.GetProcessById((int)pid).ProcessName; } catch {}
        return name + ":" + pid;
    }
    static IntPtr Proc(int code, IntPtr w, IntPtr l) {
        if (code >= 0) {
            int m = (int)w;
            // 0x200 is WM_MOUSEMOVE: the cursor poll covers motion, the hook
            // reports buttons and wheel only.
            if (m != 0x200) {
                MSLL d = (MSLL)Marshal.PtrToStructure(l, typeof(MSLL));
                string src = (d.flags & 1) != 0 ? ((d.flags & 2) != 0 ? "INJECTED(low-IL)" : "INJECTED") : "hardware";
                // Touch and pen promoted to mouse carry this signature in
                // dwExtraInfo, so a touchscreen or tablet shows up here.
                long ex = (long)d.extra;
                string pen = ((ex & 0xFFFFFF00) == 0xFF515700) ? " touch/pen" : "";
                Add(string.Format("{0} hook  msg=0x{1:X3} at ({2},{3}) {4}{5} extra=0x{6:X} under={7} fg={8}",
                    Ts(), m, d.pt.X, d.pt.Y, src, pen, ex, Owner(WindowFromPoint(d.pt)), Owner(GetForegroundWindow())));
            }
        }
        return CallNextHookEx(IntPtr.Zero, code, w, l);
    }
    // Listens for `ms` on the calling thread. A low-level hook is delivered
    // through the installing thread's message queue, so this has to pump.
    public static List<string> Watch(int ms, string path) {
        log = new List<string>();
        sink = string.IsNullOrEmpty(path) ? null : path;
        keep = new HookProc(Proc);
        IntPtr h = SetWindowsHookEx(14, keep, GetModuleHandle(null), 0);
        if (h == IntPtr.Zero) { Add("SetWindowsHookEx failed: " + Marshal.GetLastWin32Error()); return log; }
        var end = DateTime.UtcNow.AddMilliseconds(ms);
        POINT last; GetCursorPos(out last);
        IntPtr lastFg = GetForegroundWindow();
        Add(string.Format("{0} start cursor=({1},{2}) fg={3}", Ts(), last.X, last.Y, Owner(lastFg)));
        while (DateTime.UtcNow < end) {
            MSG msg;
            while (PeekMessage(out msg, IntPtr.Zero, 0, 0, 1)) {}
            POINT p; GetCursorPos(out p);
            if (p.X != last.X || p.Y != last.Y) {
                Add(string.Format("{0} move  ({1},{2}) -> ({3},{4})", Ts(), last.X, last.Y, p.X, p.Y));
                last = p;
            }
            IntPtr fg = GetForegroundWindow();
            if (fg != lastFg) { Add(string.Format("{0} focus {1} -> {2}", Ts(), Owner(lastFg), Owner(fg))); lastFg = fg; }
            System.Threading.Thread.Sleep(2);
        }
        UnhookWindowsHookEx(h);
        Add(Ts() + " end");
        return log;
    }
}
"@
# Without this, GetClientRect/ClientToScreen report DPI-virtualised pixels while
# the screen grab uses physical ones, and every capture is offset by the scale
# factor.
[void][ArpgWin]::SetProcessDPIAware()


function Resolve-Root {
    if ($ProjectRoot) { return $ProjectRoot }
    # driver.ps1 lives at <root>/.claude/skills/run-arpg/
    return (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
}

# The real .exe is resolved BEFORE the godot.cmd shim, deliberately.
# Start-Process -PassThru on a .cmd hands back the cmd.exe interpreter, not the
# game: its MainWindowHandle is a hidden 0x0 console, so the driver focused and
# measured the wrong window while the game ran unattended in a sibling process.
# Every screenshot was then just whatever happened to be on top of the desktop.
function Resolve-Godot {
    $pkg = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe"
    $exe = Get-ChildItem $pkg -Filter "Godot_v*_win64.exe" -Recurse -ErrorAction SilentlyContinue |
           Where-Object { $_.Name -notlike "*console*" } | Select-Object -First 1
    if ($exe) { return $exe.FullName }
    $cmd = Get-Command godot -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source -like "*.exe") { return $cmd.Source }
    # Last resort. Launch still works; window discovery falls back to scanning
    # child processes, because this pid will be the interpreter's.
    $shim = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links\godot.cmd"
    if (Test-Path $shim) { return $shim }
    throw "Godot not found. winget install GodotEngine.GodotEngine"
}


# The launched pid plus every descendant, so a shim launch still finds the game.
function Get-ProcessTree($rootId) {
    $ids = @([int]$rootId)
    $frontier = @([int]$rootId)
    while ($frontier.Count -gt 0) {
        $kids = @()
        foreach ($parent in $frontier) {
            $found = Get-CimInstance Win32_Process -Filter "ParentProcessId = $parent" -ErrorAction SilentlyContinue
            foreach ($k in $found) {
                if ($ids -notcontains [int]$k.ProcessId) {
                    $ids += [int]$k.ProcessId
                    $kids += [int]$k.ProcessId
                }
            }
        }
        $frontier = $kids
    }
    return $ids
}

# Returns @{ Proc; Hwnd } or $null.
#
# The window handle is read from the state file rather than from
# Process.MainWindowHandle. .NET only populates that property when it decides
# the process has a "main" window, and for a re-fetched Godot process it comes
# back 0 -- which silently produced a 0x0 client rect and sent every click to
# screen (0,0). Invoke-Launch captures the handle while it is demonstrably
# valid and persists it.
function Get-GameProcess {
    if (-not (Test-Path $PidFile)) { return $null }
    $parts = (Get-Content $PidFile) -split '\s+'
    if ($parts.Count -lt 2) { return $null }
    $p = Get-Process -Id ([int]$parts[0]) -ErrorAction SilentlyContinue
    if (-not $p -or $p.HasExited) { return $null }
    return @{ Proc = $p; Hwnd = [IntPtr][int64]$parts[1] }
}

function Invoke-Launch {
    $existing = Get-GameProcess
    if ($existing) {
        Write-Output "already running pid=$($existing.Proc.Id)"
        return
    }

    $root = Resolve-Root
    $godot = Resolve-Godot

    # Get the pointer out of the way before the window is ever created. Godot
    # reads a phantom left-button press when a window activates under the
    # cursor, and at launch that press lands on a real map tile and issues a
    # move or attack order -- so the game is already several seconds into an
    # unrequested fight by the time the first screenshot is taken. There is no
    # window to measure yet, so park at the corner of the virtual desktop.
    $screen = [System.Windows.Forms.SystemInformation]::VirtualScreen
    [void][ArpgWin]::SetCursorPos(($screen.X + 10), ($screen.Y + 10))

    # Launched through WMI rather than Start-Process. The game must satisfy two
    # things at once, and the obvious approaches each break one of them:
    #
    #   Start-Process on the .exe   -> right pid, but the game is a child of the
    #                                  agent's shell and is reaped with it.
    #   Start-Process on the .cmd   -> survives (the game is an orphaned
    #                                  grandchild of the interpreter), but the
    #                                  returned pid is cmd.exe's.
    #
    # Win32_Process.Create is spawned by the WMI service, so the game belongs to
    # no job object of ours and outlives the shell -- and it still returns the
    # real pid.
    Start-Guard
    $cmd = "`"$godot`" --path `"$root`""
    if ($Scene) { $cmd += " $Scene" }
    if ($GameArgs) { $cmd += " -- $GameArgs" }
    $spawn = Invoke-CimMethod -ClassName Win32_Process -MethodName Create `
        -Arguments @{ CommandLine = $cmd }
    if ($spawn.ReturnValue -ne 0) {
        throw "Win32_Process.Create failed (code $($spawn.ReturnValue))"
    }
    $launchedId = [int]$spawn.ProcessId

    # Poll for a real window across the whole process tree. MainWindowHandle is
    # not usable: for a .cmd launch it is the interpreter's hidden console, and
    # even for a direct .exe launch Godot briefly owns a 0x0 helper window. The
    # non-zero client rect is the actual readiness signal -- accepting a 0x0
    # window is what made every previous capture a picture of the desktop.
    $hwnd = 0
    $gamePid = 0
    for ($i = 0; $i -lt 80; $i++) {
        Start-Sleep -Milliseconds 250
        $tree = Get-ProcessTree $launchedId
        $hwnd = [ArpgWin]::FindWindow([long[]]$tree)
        if ($hwnd -ne 0) {
            [ArpgWin]::GetWindowThreadProcessId([IntPtr]$hwnd, [ref]$gamePid) | Out-Null
            break
        }
        # Only a launch that dies without ever mapping a window is a failure. A
        # shim launch legitimately lets the interpreter exit while the game runs
        # on as an orphan, so "root pid gone" alone proves nothing.
        $alive = Get-Process -Id $launchedId -ErrorAction SilentlyContinue
        if (-not $alive -and $tree.Count -le 1) { throw "game exited during startup" }
    }
    if ($hwnd -eq 0) { throw "no usable window after 20s (0x0 client rect only)" }

    # Persist the pid that OWNS THE WINDOW, not the launcher's -- otherwise
    # `stop` kills the shim and leaves the game running. Store hwnd too; see
    # Get-GameProcess for why it cannot be re-derived later.
    "$gamePid $hwnd" | Set-Content $PidFile

    # Show it explicitly. Launched from an agent session the window can come up
    # minimised or unmapped, and GetClientRect on such a window returns 0x0
    # while ClientToScreen maps everything to (0,0) -- which sends every click
    # to the corner of the desktop instead of into the game.
    [void][ArpgWin]::ShowWindow([IntPtr]$hwnd, 9)   # SW_RESTORE
    [void][ArpgWin]::SetForegroundWindow([IntPtr]$hwnd)

    # The window exists before Godot has drawn anything; give it a moment or the
    # first screenshot is an empty frame.
    Start-Sleep -Milliseconds 1200
    Write-Output "launched pid=$gamePid hwnd=$hwnd"
}

function Invoke-Focus($game) {
    [void][ArpgWin]::ShowWindow($game.Hwnd, 9)   # SW_RESTORE
    # SetForegroundWindow alone is not enough: Windows refuses foreground
    # activation requested by a process that does not already own it, so the
    # call silently no-ops and the game stays buried behind the editor. The
    # capture then shows whatever IS on top, cropped to the game's rectangle --
    # a screenshot that looks plausible and contains no game at all.
    # Pinning the window topmost needs no such rights.
    [void][ArpgWin]::SetWindowPos($game.Hwnd, [ArpgWin]::HWND_TOPMOST, 0, 0, 0, 0,
        ([ArpgWin]::SWP_NOMOVE -bor [ArpgWin]::SWP_NOSIZE -bor [ArpgWin]::SWP_SHOWWINDOW))
    [void][ArpgWin]::BringWindowToTop($game.Hwnd)
    [void][ArpgWin]::SetForegroundWindow($game.Hwnd)
    Start-Sleep -Milliseconds 600
    # Fail loudly. A 0x0 client rect means the handle is not the game window,
    # and every downstream operation degrades into something that looks like it
    # worked: the screenshot becomes a picture of the desktop and the click goes
    # to screen (0,0).
    $size = Get-ClientSize $game
    if ($size.W -le 0 -or $size.H -le 0) {
        throw "window $([int64]$game.Hwnd) has a 0x0 client rect; stop and relaunch"
    }
}

function Invoke-Shot($path) {
    $game = Get-GameProcess
    if (-not $game) { throw "not running; ./driver.ps1 launch first" }

    # Park the cursor off the window BEFORE foregrounding. Activating a window
    # while the pointer is over it makes Godot observe a left-button press that
    # nobody made, which latches hold-to-move on and sends the character walking
    # at the cursor -- so the act of screenshotting the game changes it. Parked
    # outside, any such phantom press resolves to an out-of-bounds tile and is
    # rejected by request_move(), leaving the run undisturbed.
    $origin = New-Object ArpgWin+POINT
    $origin.X = 0; $origin.Y = 0
    [void][ArpgWin]::ClientToScreen($game.Hwnd, [ref]$origin)
    if (-not $KeepCursor) {
        [void][ArpgWin]::SetCursorPos(($origin.X - 40), ($origin.Y - 40))
        Invoke-Focus $game
    }

    # Grab the entire virtual desktop. PrintWindow returns a black frame for
    # Godot's OpenGL surface, and per-window rects drift under multi-monitor
    # DPI scaling -- the full grab sidesteps both.
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $gfx.Dispose()

    # A full-desktop PNG is mostly editor and terminal; the game is a small
    # rectangle in the corner of it, too small to read once scaled down. Crop to
    # the client area so what lands on disk is the game and nothing else.
    if ($NoCrop) {
        $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        Write-Output "shot -> $path ($($b.Width)x$($b.Height) at $($b.X),$($b.Y)) [full desktop]"
        return
    }

    $size = Get-ClientSize $game
    $origin = New-Object ArpgWin+POINT
    $origin.X = 0; $origin.Y = 0
    [void][ArpgWin]::ClientToScreen($game.Hwnd, [ref]$origin)
    $rect = New-Object System.Drawing.Rectangle(
        ($origin.X - $b.X), ($origin.Y - $b.Y), $size.W, $size.H)
    $crop = $bmp.Clone($rect, $bmp.PixelFormat)
    $crop.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $crop.Dispose(); $bmp.Dispose()
    Write-Output "shot -> $path ($($size.W)x$($size.H) client at screen $($origin.X),$($origin.Y))"
}

function Invoke-Click($cx, $cy) {
    $game = Get-GameProcess
    if (-not $game) { throw "not running; ./driver.ps1 launch first" }
    Invoke-Focus $game

    $pt = New-Object ArpgWin+POINT
    $pt.X = $cx; $pt.Y = $cy
    [void][ArpgWin]::ClientToScreen($game.Hwnd, [ref]$pt)

    [void][ArpgWin]::SetCursorPos($pt.X, $pt.Y)
    Start-Sleep -Milliseconds 80
    [ArpgWin]::mouse_event([ArpgWin]::LEFTDOWN, 0, 0, 0, [IntPtr]::Zero)
    # Hold. main.gd only re-paths from _physics_process while the button is
    # down, so a press+release inside one 16.6 ms tick is silently dropped.
    Start-Sleep -Milliseconds $HoldMs
    [ArpgWin]::mouse_event([ArpgWin]::LEFTUP, 0, 0, 0, [IntPtr]::Zero)
    Write-Output "click client=($cx,$cy) screen=($($pt.X),$($pt.Y)) held=${HoldMs}ms"
}

# --- drag primitives ---------------------------------------------------------
#
# `click` cannot express a drag, and a drag is not a click with a longer hold:
# the inventory panel decides what a press meant from how far the cursor
# travelled before the release. These are deliberately three commands rather
# than one `drag` so a screenshot can be taken mid-flight, with the button still
# down and the ghost following the cursor -- which is the only way to photograph
# the thing at all.
#
# Compose them in ONE PowerShell call, like everything else here:
#
#   & $d press   -X 120 -Y 200
#   & $d move    -X 300 -Y 260
#   & $d shot    -Out mid-drag.png
#   & $d release -X 300 -Y 260

function Get-ScreenPoint($game, $cx, $cy) {
    $pt = New-Object ArpgWin+POINT
    $pt.X = $cx; $pt.Y = $cy
    [void][ArpgWin]::ClientToScreen($game.Hwnd, [ref]$pt)
    return $pt
}

function Invoke-Press($cx, $cy) {
    $game = Get-GameProcess
    if (-not $game) { throw "not running; ./driver.ps1 launch first" }
    # Focus here and nowhere else in the gesture. Activating a window under the
    # cursor makes Godot observe a left-button press nobody made (see SKILL.md),
    # so re-focusing between press and release would inject a second press
    # halfway through the drag.
    Invoke-Focus $game

    $pt = Get-ScreenPoint $game $cx $cy
    [void][ArpgWin]::SetCursorPos($pt.X, $pt.Y)
    Start-Sleep -Milliseconds 80
    [ArpgWin]::mouse_event([ArpgWin]::LEFTDOWN, 0, 0, 0, [IntPtr]::Zero)
    Write-Output "press client=($cx,$cy) screen=($($pt.X),$($pt.Y))"
}

## Moves the cursor there in a few steps rather than one jump. The panel
## promotes a press to a drag from _process, so the cursor has to be observed
## somewhere other than where it started for at least one frame.
function Invoke-Move($cx, $cy) {
    $game = Get-GameProcess
    if (-not $game) { throw "not running; ./driver.ps1 launch first" }

    $from = New-Object ArpgWin+POINT
    [void][ArpgWin]::GetCursorPos([ref]$from)
    $to = Get-ScreenPoint $game $cx $cy

    $steps = 8
    for ($i = 1; $i -le $steps; $i++) {
        $t = $i / $steps
        [void][ArpgWin]::SetCursorPos(
            [int]($from.X + ($to.X - $from.X) * $t),
            [int]($from.Y + ($to.Y - $from.Y) * $t))
        Start-Sleep -Milliseconds 25
    }
    Write-Output "move client=($cx,$cy) screen=($($to.X),$($to.Y))"
}

function Invoke-Release($cx, $cy) {
    $game = Get-GameProcess
    if (-not $game) { throw "not running; ./driver.ps1 launch first" }
    $pt = Get-ScreenPoint $game $cx $cy
    [void][ArpgWin]::SetCursorPos($pt.X, $pt.Y)
    Start-Sleep -Milliseconds 60
    [ArpgWin]::mouse_event([ArpgWin]::LEFTUP, 0, 0, 0, [IntPtr]::Zero)
    Write-Output "release client=($cx,$cy) screen=($($pt.X),$($pt.Y))"
}

# Virtual-key codes for the keys the game actually binds. Kept as an explicit
# table rather than parsed from the string, so an unsupported key fails loudly
# here instead of silently sending nothing.
$VkTable = @{
    "escape" = 0x1B; "esc" = 0x1B; "space" = 0x20
    "f1" = 0x70; "f5" = 0x74
    "f" = 0x46; "m" = 0x4D; "i" = 0x49; "c" = 0x43; "q" = 0x51
}

function Invoke-Key($name) {
    $game = Get-GameProcess
    if (-not $game) { throw "not running; ./driver.ps1 launch first" }
    $key = $name.ToLower()
    if (-not $VkTable.ContainsKey($key)) {
        throw "unknown key '$name'; known: $($VkTable.Keys -join ', ')"
    }
    Invoke-Focus $game

    # Sent as a scancode, not a virtual key. Godot's InputEventKey carries
    # `physical_keycode`, and project.godot's actions are all bound physically
    # (that is what makes them layout-independent). A keybd_event without
    # KEYEVENTF_SCANCODE delivers keycode but leaves physical_keycode at 0, so
    # `is_action_pressed` never matches and the keypress does nothing at all --
    # which looks exactly like a game that ignores the key.
    $vk = [byte]$VkTable[$key]
    $scan = [byte][ArpgWin]::MapVirtualKey($vk, [ArpgWin]::MAPVK_VK_TO_VSC)
    [ArpgWin]::keybd_event($vk, $scan, [ArpgWin]::KEYEVENTF_SCANCODE, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 60
    [ArpgWin]::keybd_event($vk, $scan,
        [ArpgWin]::KEYEVENTF_SCANCODE -bor [ArpgWin]::KEYEVENTF_KEYUP, [IntPtr]::Zero)
    # Let the game process it before the next command screenshots the result.
    Start-Sleep -Milliseconds 120
    Write-Output "key $key (vk=0x$('{0:X2}' -f $vk) scan=0x$('{0:X2}' -f $scan))"
}

function Get-ClientSize($g) {
    $r = New-Object ArpgWin+RECT
    [void][ArpgWin]::GetClientRect($g.Hwnd, [ref]$r)
    return @{ W = ($r.R - $r.L); H = ($r.B - $r.T) }
}

function Invoke-Hud {
    $g = Get-GameProcess
    if (-not $g) { Write-Output "not running"; return }
    $size = Get-ClientSize $g
    Write-Output ("pid={0} hwnd={1} up={2}s client={3}x{4}" -f `
        $g.Proc.Id, [int64]$g.Hwnd, `
        [math]::Round(((Get-Date) - $g.Proc.StartTime).TotalSeconds, 1), `
        $size.W, $size.H)
}

# Listens to the whole desktop's mouse for -Seconds without sending anything:
# every button and wheel event with its source (hardware vs injected), the
# window under it and the foreground window, plus every cursor move and focus
# change. Timestamps are UTC wall clock, so they line up with anything the game
# logs from Time.get_unix_time_from_system(). Built to answer one question --
# where do the clicks come from that reach the game while the driver is idle?
function Invoke-Watch($secs, $path) {
    if ($path) { Remove-Item $path -ErrorAction SilentlyContinue }
    $lines = [ArpgHook]::Watch($secs * 1000, $path)
    if (-not $path) { $lines }
}

# --- contamination guard -----------------------------------------------------
#
# Every launch runs `watch` in a hidden background process for the whole run,
# and `stop` reads its log back. The driver cannot stop someone at the machine
# clicking -- and the game is pinned topmost, so it sits over whatever they were
# working in -- but it can say so, instead of a moving screenshot being "possibly
# contaminated" forever. See SKILL.md, "Real clicks reach the game".
$WatchFile = Join-Path $env:TEMP "arpg_driver_watch.log"
$WatchPidFile = Join-Path $env:TEMP "arpg_driver_watch_pid.txt"

function Start-Guard {
    Stop-Guard | Out-Null
    $p = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"",
        "watch", "-Seconds", "900", "-Out", "`"$WatchFile`"")
    "$($p.Id)" | Set-Content $WatchPidFile
}

function Stop-Guard {
    if (-not (Test-Path $WatchPidFile)) { return }
    $id = [int](Get-Content $WatchPidFile)
    Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
    Remove-Item $WatchPidFile -ErrorAction SilentlyContinue
}

## Summarises the guard's log against the game's pid. Every hardware press over
## the game counts, including one on the exact pixel of a driver press: the game
## receives that too (as a second click), whether it is someone clicking without
## moving the mouse -- the press lands wherever the driver left the cursor -- or
## something re-emitting the driver's input. It is marked, not excused.
function Read-Guard($gamePid) {
    if (-not (Test-Path $WatchFile)) { return "guard: no log (watcher never started?)" }
    $rx = '^(\S+) hook  msg=0x201 at \((-?\d+),(-?\d+)\) (\S+).* under=[^:]+:(\d+) '
    $presses = @()
    foreach ($line in Get-Content $WatchFile) {
        if ($line -match $rx) {
            $presses += [pscustomobject]@{
                X = [int]$Matches[2]; Y = [int]$Matches[3]
                Src = $Matches[4]; Under = [int]$Matches[5]; Line = $line }
        }
    }
    $injected = @($presses | Where-Object { $_.Src -like "INJECTED*" })
    $stray = @($presses | Where-Object { $_.Src -eq "hardware" -and $_.Under -eq $gamePid })
    if ($stray.Count -eq 0) {
        return "guard: clean -- no real mouse press reached the game ($($injected.Count) driver presses)"
    }
    $out = @("guard: WARNING $($stray.Count) real mouse press(es) reached the game during this run;",
             "       anything photographed after the first one may show their effect:")
    $out += $stray | ForEach-Object {
        $h = $_
        $twin = $injected | Where-Object { $_.X -eq $h.X -and $_.Y -eq $h.Y }
        "         $($h.Line)$(if ($twin) { '  [on a driver press''s pixel]' })"
    }
    return $out
}

function Invoke-Stop {
    $g = Get-GameProcess
    Stop-Guard
    if ($g) {
        Stop-Process -Id $g.Proc.Id -Force
        Write-Output "stopped pid=$($g.Proc.Id)"
        Read-Guard $g.Proc.Id
    }
    else { Write-Output "not running" }
    Remove-Item $PidFile -ErrorAction SilentlyContinue
}


switch ($Command) {
    "launch" { Invoke-Launch }
    "shot"   { if (-not $Out) { throw "-Out required" }; Invoke-Shot $Out }
    "click"  { Invoke-Click $X $Y }
    "press"   { Invoke-Press $X $Y }
    "move"    { Invoke-Move $X $Y }
    "release" { Invoke-Release $X $Y }
    "key"    { if (-not $Key) { throw "-Key required" }; Invoke-Key $Key }
    "hud"    { Invoke-Hud }
    "stop"   { Invoke-Stop }
    "watch"  { Invoke-Watch $Seconds $Out }
    "smoke"  {
        if (-not $Out) { throw "-Out required" }
        # Straight into the game. Without this, smoke predates the main menu and
        # its click just selects a class card, so "after" differs from "before"
        # without any gameplay having happened.
        if (-not $GameArgs) { $GameArgs = "--skip-menu" }
        Invoke-Launch
        Invoke-Hud
        Invoke-Shot ($Out -replace '\.png$', '-before.png')
        # A short step down and left of the player, who the camera keeps at
        # the centre. The old fixed 0.38/0.40 of the window predated the town
        # and lands on its ring wall, which the game rightly refuses -- so the
        # smoke "failed" by the game working. Read the HUD's `tile` in the two
        # shots: it should differ.
        $size = Get-ClientSize (Get-GameProcess)
        Invoke-Click ([int]($size.W / 2) - 96) ([int]($size.H / 2) + 64)
        Start-Sleep -Milliseconds 1800
        Invoke-Shot ($Out -replace '\.png$', '-after.png')
        Invoke-Stop
    }
}
