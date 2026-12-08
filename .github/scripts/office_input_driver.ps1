param(
    [Parameter(Mandatory = $true)]
    [string]$Peer,
    [Parameter(Mandatory = $true)]
    [string]$Marker,
    [Parameter(Mandatory = $true)]
    [string]$LogPath
)

if ($Marker -notmatch '^[A-Za-z0-9]+$') {
    throw 'Input marker must contain only letters and digits'
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace OfficeIntegration {
    public sealed class WindowInfo {
        public IntPtr Handle;
        public string Title;
        public uint ProcessId;
    }

    public static class WindowTools {
        private delegate bool EnumWindowsProc(IntPtr handle, IntPtr parameter);

        [DllImport("user32.dll")]
        private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr parameter);
        [DllImport("user32.dll")]
        private static extern bool IsWindowVisible(IntPtr handle);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetWindowText(IntPtr handle, StringBuilder text, int maximum);
        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr handle, out uint processId);
        [DllImport("user32.dll")]
        public static extern bool SetForegroundWindow(IntPtr handle);
        [DllImport("user32.dll")]
        public static extern bool ShowWindowAsync(IntPtr handle, int command);
        [DllImport("user32.dll")]
        public static extern bool GetWindowRect(IntPtr handle, out RECT rectangle);
        [DllImport("user32.dll")]
        public static extern bool SetCursorPos(int x, int y);
        [DllImport("user32.dll")]
        public static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern uint SendInput(uint count, INPUT[] inputs, int size);

        private const uint INPUT_KEYBOARD = 1;
        private const uint KEYEVENTF_KEYUP = 0x0002;
        private const uint KEYEVENTF_UNICODE = 0x0004;

        [StructLayout(LayoutKind.Sequential)]
        public struct MOUSEINPUT {
            public int dx;
            public int dy;
            public uint mouseData;
            public uint dwFlags;
            public uint time;
            public UIntPtr dwExtraInfo;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct HARDWAREINPUT {
            public uint uMsg;
            public ushort wParamL;
            public ushort wParamH;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct KEYBDINPUT {
            public ushort wVk;
            public ushort wScan;
            public uint dwFlags;
            public uint time;
            public UIntPtr dwExtraInfo;
        }

        [StructLayout(LayoutKind.Explicit)]
        public struct InputUnion {
            [FieldOffset(0)] public MOUSEINPUT mi;
            [FieldOffset(0)] public KEYBDINPUT ki;
            [FieldOffset(0)] public HARDWAREINPUT hi;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct INPUT {
            public uint type;
            public InputUnion U;
        }

        public static void SendUnicode(string text) {
            foreach (char character in text) {
                var inputs = new INPUT[2];
                inputs[0].type = INPUT_KEYBOARD;
                inputs[0].U.ki.wScan = character;
                inputs[0].U.ki.dwFlags = KEYEVENTF_UNICODE;
                inputs[1].type = INPUT_KEYBOARD;
                inputs[1].U.ki.wScan = character;
                inputs[1].U.ki.dwFlags = KEYEVENTF_UNICODE | KEYEVENTF_KEYUP;
                if (SendInput(2, inputs, Marshal.SizeOf(typeof(INPUT))) != 2) {
                    throw new Exception("SendInput failed with Win32 error " + Marshal.GetLastWin32Error());
                }
                System.Threading.Thread.Sleep(35);
            }
        }

        public struct RECT {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        public static WindowInfo[] TopLevelWindows() {
            var result = new List<WindowInfo>();
            EnumWindows((handle, parameter) => {
                if (!IsWindowVisible(handle)) return true;
                var text = new StringBuilder(1024);
                if (GetWindowText(handle, text, text.Capacity) == 0) return true;
                uint processId;
                GetWindowThreadProcessId(handle, out processId);
                result.Add(new WindowInfo {
                    Handle = handle,
                    Title = text.ToString(),
                    ProcessId = processId
                });
                return true;
            }, IntPtr.Zero);
            return result.ToArray();
        }
    }
}
'@

$windows = [OfficeIntegration.WindowTools]::TopLevelWindows()
$rows = foreach ($window in $windows) {
    $process = Get-Process -Id $window.ProcessId -ErrorAction SilentlyContinue
    [PSCustomObject]@{
        Handle = $window.Handle.ToInt64()
        ProcessId = $window.ProcessId
        ProcessName = $process.ProcessName
        Title = $window.Title
    }
}
$rows | Export-Csv -NoTypeInformation -Encoding UTF8 -Path $LogPath

$target = $rows | Where-Object {
    $_.ProcessName -match 'rustdesk' -and $_.Title -like "*$Peer*"
} | Select-Object -First 1
if ($null -eq $target) {
    throw "No RustDesk remote window title contains peer $Peer"
}

$handle = [IntPtr]::new([int64]$target.Handle)
[OfficeIntegration.WindowTools]::ShowWindowAsync($handle, 9) | Out-Null
[OfficeIntegration.WindowTools]::SetForegroundWindow($handle) | Out-Null
Start-Sleep -Seconds 3
$rectangle = New-Object OfficeIntegration.WindowTools+RECT
if (-not [OfficeIntegration.WindowTools]::GetWindowRect($handle, [ref]$rectangle)) {
    throw 'Unable to read the remote window position'
}
$x = [int](($rectangle.Left + $rectangle.Right) / 2)
$y = [int](($rectangle.Top + $rectangle.Bottom) / 2)
[OfficeIntegration.WindowTools]::SetCursorPos($x, $y) | Out-Null
[OfficeIntegration.WindowTools]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
[OfficeIntegration.WindowTools]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Seconds 2
[OfficeIntegration.WindowTools]::SendUnicode($Marker)
Write-Output "Sent one click and marker $Marker to window $($target.Title)"
