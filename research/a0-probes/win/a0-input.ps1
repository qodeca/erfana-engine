# A0 probe – Windows input helper. main.js starts it once and talks to it over stdin/stdout, one line each way:
#   in:  op<TAB>arg<TAB>arg...     out: one JSON line, {"ok":true,...} or {"err":"..."}
# Real input goes through SendInput (no admin needed); it works only on an unlocked, interactive desktop.
# Every key and click first checks that the foreground window belongs to the Electron main process (args[0]),
# and sends nothing if it does not. Two limits: "activate" taps Alt while another program may still be in front,
# and the click check does not look at which window is under the pointer. Do not use the machine during a run.
param([Parameter(Mandatory = $true)][uint32]$TargetPid)
$ErrorActionPreference = 'Stop'
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class A0Input {
  [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Explicit)] struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
  [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public UNION u; }
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int l, t, r, b; }
  delegate bool EnumProc(IntPtr h, IntPtr p);
  [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr p);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("user32.dll")] static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
  [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr h);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);

  static uint target;
  static string J(string s) { return "\"" + (s ?? "").Replace("\\", "\\\\").Replace("\"", "\\\"") + "\""; }
  static uint FgPid() { uint p; GetWindowThreadProcessId(GetForegroundWindow(), out p); return p; }
  static string Guard() {
    uint p = FgPid();
    return p == target ? null : "{\"err\":\"foreground window is not the probe (pid " + p + "), input not sent\"}";
  }
  static INPUT Key(ushort vk, bool up) {
    var i = new INPUT { type = 1 };
    i.u.ki.wVk = vk; i.u.ki.wScan = (ushort)MapVirtualKey(vk, 0); i.u.ki.dwFlags = up ? 2u : 0u;
    return i;
  }
  static string Send(INPUT[] a) {
    uint n = SendInput((uint)a.Length, a, Marshal.SizeOf(typeof(INPUT)));
    return n == a.Length ? null : "{\"err\":\"SendInput sent " + n + " of " + a.Length + ", error " + Marshal.GetLastWin32Error() + "\"}";
  }
  static ushort Vk(string k) {
    if (k == "Return") return 0x0D;
    if (k.Length == 1 && char.IsLetterOrDigit(k[0])) return (ushort)char.ToUpperInvariant(k[0]);
    throw new ArgumentException("unknown key " + k);
  }
  static string Tap(string k) {
    string g = Guard(); if (g != null) return g;
    ushort vk = Vk(k);
    return Send(new[] { Key(vk, false), Key(vk, true) });
  }

  public static void Loop(uint pid) {
    target = pid;
    SetProcessDpiAwarenessContext(new IntPtr(-4)); // per-monitor v2: coordinates below are physical pixels
    string line;
    while ((line = Console.In.ReadLine()) != null) {
      string res;
      try { res = Do(line.Split('\t')); } catch (Exception e) { res = "{\"err\":" + J(e.GetType().Name + ": " + e.Message) + "}"; }
      Console.Out.WriteLine(res ?? "{\"ok\":true}"); Console.Out.Flush();
    }
  }

  static string Do(string[] a) {
    switch (a[0]) {
      case "ping": {
        IntPtr d = OpenInputDesktop(0, false, 0x0100); // DESKTOP_SWITCHDESKTOP: fails while the desktop is locked
        bool open = d != IntPtr.Zero; if (open) CloseDesktop(d);
        return "{\"ok\":true,\"inputDesktop\":" + (open ? "true" : "false") + ",\"inputSize\":" + Marshal.SizeOf(typeof(INPUT)) + "}";
      }
      case "activate": {
        IntPtr h = new IntPtr(long.Parse(a[1]));
        if (IsIconic(h)) ShowWindow(h, 9);
        if (FgPid() != target) {
          // the foreground lock lets only the process with the last input change the foreground: tap Alt first
          Send(new[] { Key(0x12, false), Key(0x12, true) });
          SetForegroundWindow(h); BringWindowToTop(h);
        }
        for (int i = 0; i < 50 && FgPid() != target; i++) Thread.Sleep(20);
        return FgPid() == target ? "{\"ok\":true}" : "{\"err\":\"could not bring the probe window to the foreground\"}";
      }
      case "keys": {
        int delay = int.Parse(a[2]);
        foreach (char c in a[1]) { string r = Tap(c.ToString()); if (r != null) return r; Thread.Sleep(delay); }
        return null;
      }
      case "key": return Tap(a[1]);
      case "click": {
        string g = Guard(); if (g != null) return g;
        int x = int.Parse(a[1]), y = int.Parse(a[2]);
        SetCursorPos(x, y); Thread.Sleep(30);
        var dn = new INPUT { type = 0 }; dn.u.mi.dwFlags = 0x0002;
        var up = new INPUT { type = 0 }; up.u.mi.dwFlags = 0x0004;
        string r = Send(new[] { dn, up }); Thread.Sleep(30);
        SetCursorPos(int.Parse(a[3]), int.Parse(a[4])); // move away, like the Linux probe
        return r;
      }
      case "shot": { // file hwnd: the probe window's visible frame only (DWM frame bounds, no invisible resize border), scaled to 50%
        RECT f; int hr = DwmGetWindowAttribute(new IntPtr(long.Parse(a[2])), 9, out f, Marshal.SizeOf(typeof(RECT))); // DWMWA_EXTENDED_FRAME_BOUNDS
        if (hr != 0) return "{\"err\":\"DwmGetWindowAttribute failed " + hr + "\"}";
        int x = f.l, y = f.t, w = f.r - f.l, h = f.b - f.t;
        using (var full = new Bitmap(w, h)) {
          using (var gr = Graphics.FromImage(full)) gr.CopyFromScreen(x, y, 0, 0, new Size(w, h));
          using (var half = new Bitmap(full, new Size(w / 2, h / 2))) half.Save(a[1], ImageFormat.Png);
        }
        return null;
      }
      case "windows": { // visible top-level windows of the probe process only
        var list = new List<string>();
        EnumWindows((h, p) => {
          uint wp; GetWindowThreadProcessId(h, out wp);
          if (wp == target && IsWindowVisible(h)) {
            var t = new StringBuilder(256); GetWindowText(h, t, 256);
            var c = new StringBuilder(256); GetClassName(h, c, 256);
            RECT r; GetWindowRect(h, out r);
            list.Add(J("0x" + h.ToInt64().ToString("x") + " \"" + t + "\" class=" + c + " " + (r.r - r.l) + "x" + (r.b - r.t) + "+" + r.l + "+" + r.t));
          }
          return true;
        }, IntPtr.Zero);
        return "{\"ok\":true,\"windows\":[" + string.Join(",", list) + "]}";
      }
      default: throw new ArgumentException("unknown op " + a[0]);
    }
  }
}
'@
[A0Input]::Loop($TargetPid)
