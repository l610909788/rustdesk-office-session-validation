param(
    [Parameter(Mandatory = $true)]
    [string]$Peer,
    [Parameter(Mandatory = $true)]
    [string]$Marker,
    [Parameter(Mandatory = $true)]
    [string]$LogPath,
    [switch]$RequestSwitchSides,
    [switch]$CloseSession
)

if ($Marker -notmatch '^[A-Za-z0-9]+$') {
    throw 'Input marker must contain only letters and digits'
}

Add-Type -AssemblyName System.Windows.Forms
if (-not ([System.Management.Automation.PSTypeName]'OfficeIntegration.WindowTools').Type) {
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
        [DllImport("user32.dll", CharSet = CharSet.Ansi)]
        private static extern short VkKeyScan(char character);
        [DllImport("user32.dll")]
        private static extern uint MapVirtualKey(uint key, uint mapType);
        [DllImport("user32.dll")]
        private static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);

        private const byte VK_SHIFT = 0x10;
        private const uint KEYEVENTF_KEYUP = 0x0002;

        public static void SendText(string text) {
            foreach (char character in text) {
                short mapping = VkKeyScan(character);
                if (mapping < 0) {
                    throw new Exception("No virtual-key mapping for " + character);
                }
                byte key = (byte)(mapping & 0xff);
                byte scan = (byte)MapVirtualKey(key, 0);
                byte shiftScan = (byte)MapVirtualKey(VK_SHIFT, 0);
                bool shift = (mapping & 0x100) != 0;
                if (shift) keybd_event(VK_SHIFT, shiftScan, 0, UIntPtr.Zero);
                keybd_event(key, scan, 0, UIntPtr.Zero);
                System.Threading.Thread.Sleep(30);
                keybd_event(key, scan, KEYEVENTF_KEYUP, UIntPtr.Zero);
                if (shift) keybd_event(VK_SHIFT, shiftScan, KEYEVENTF_KEYUP, UIntPtr.Zero);
                System.Threading.Thread.Sleep(30);
            }
        }

        private static void Tap(byte key) {
            byte scan = (byte)MapVirtualKey(key, 0);
            keybd_event(key, scan, 0, UIntPtr.Zero);
            System.Threading.Thread.Sleep(80);
            keybd_event(key, scan, KEYEVENTF_KEYUP, UIntPtr.Zero);
        }

        public static void CloseSession() {
            Tap(0x1B); // Dismiss any remaining transient dialog.
            System.Threading.Thread.Sleep(300);
            keybd_event(0x12, (byte)MapVirtualKey(0x12, 0), 0, UIntPtr.Zero); // Alt
            Tap(0x73); // F4
            keybd_event(0x12, (byte)MapVirtualKey(0x12, 0), KEYEVENTF_KEYUP, UIntPtr.Zero);
            System.Threading.Thread.Sleep(1500);
            Tap(0x0D); // Confirm a close prompt if one is shown.
        }

        public static void SendSwitchSidesShortcut() {
            byte[] modifiers = { 0x11, 0x12, VK_SHIFT }; // Ctrl, Alt, Shift
            foreach (byte key in modifiers) {
                keybd_event(key, (byte)MapVirtualKey(key, 0), 0, UIntPtr.Zero);
                System.Threading.Thread.Sleep(50);
            }
            Tap(0x58); // X
            for (int i = modifiers.Length - 1; i >= 0; i--) {
                byte key = modifiers[i];
                keybd_event(key, (byte)MapVirtualKey(key, 0), KEYEVENTF_KEYUP, UIntPtr.Zero);
            }
            System.Threading.Thread.Sleep(1500);
            Tap(0x0D); // Confirm the Switch Sides dialog with Enter.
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
}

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
if ($CloseSession) {
    [OfficeIntegration.WindowTools]::CloseSession()
    Write-Output "Closed remote session window $($target.Title)"
} elseif ($RequestSwitchSides) {
    [OfficeIntegration.WindowTools]::SendSwitchSidesShortcut()
    Write-Output "Sent and confirmed the Switch Sides shortcut in window $($target.Title)"
} else {
    [OfficeIntegration.WindowTools]::SendText($Marker)
    Write-Output "Sent one click and marker $Marker to window $($target.Title)"
}
