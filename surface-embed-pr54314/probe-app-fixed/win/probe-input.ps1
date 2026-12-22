# G3 probe - Windows helper (the macOS probe uses osascript and screencapture for the same jobs).
# main.js starts it once and talks to it over stdin/stdout, one line each way:
#   in:  op<TAB>arg<TAB>arg...     out: one JSON line, {"ok":true,...} or {"err":"..."}
# Ops: ping, front, activate <hwnd>, key <name> [ctrl|shift], shot <file> <hwnd>, region <file> <x> <y> <w> <h>, uia <hwnd>.
# Real input goes through SendInput (no admin); it works only on an unlocked, interactive desktop. Every key first
# checks that the foreground window belongs to the probe's main process (the pid given at start), so no key ever
# lands in another program. Adapted from the A0 probe's win/a0-input.ps1 (test/a0-probes branch).
param([Parameter(Mandatory = $true)][uint32]$TargetPid)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type -ReferencedAssemblies System.Drawing, UIAutomationClient, UIAutomationTypes, WindowsBase -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Automation;

public static class ProbeInput {
  [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Explicit)] struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
  [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public UNION u; }
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int l, t, r, b; }
  [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("user32.dll")] static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
  [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr h);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);

  static uint target;
  static string J(string s) {
    var b = new StringBuilder("\"");
    foreach (char c in s ?? "") {
      if (c == '\\' || c == '"') b.Append('\\').Append(c);
      else if (c < 0x20) b.AppendFormat("\\u{0:x4}", (int)c);
      else b.Append(c);
    }
    return b.Append('"').ToString();
  }
  static uint FgPid() { uint p; GetWindowThreadProcessId(GetForegroundWindow(), out p); return p; }
  static bool InputDesktopOpen() {
    IntPtr d = OpenInputDesktop(0, false, 0x0100); // DESKTOP_SWITCHDESKTOP: fails while the desktop is locked
    bool open = d != IntPtr.Zero; if (open) CloseDesktop(d); return open;
  }
  static INPUT Key(ushort vk, bool up) {
    var i = new INPUT { type = 1 };
    i.u.ki.wVk = vk; i.u.ki.wScan = (ushort)MapVirtualKey(vk, 0); i.u.ki.dwFlags = up ? 2u : 0u;
    return i;
  }
  static ushort Vk(string k) {
    switch (k) {
      case "Escape": return 0x1B;
      case "Return": return 0x0D;
      case "Tab": return 0x09;
      case "Down": return 0x28;
      case "Up": return 0x26;
    }
    if (k.Length == 1 && char.IsLetterOrDigit(k[0])) return (ushort)char.ToUpperInvariant(k[0]);
    throw new ArgumentException("unknown key " + k);
  }
  static string Send(INPUT[] a) {
    uint n = SendInput((uint)a.Length, a, Marshal.SizeOf(typeof(INPUT)));
    return n == a.Length ? null : "{\"err\":\"SendInput sent " + n + " of " + a.Length + ", error " + Marshal.GetLastWin32Error() + "\"}";
  }
  static void Save(Bitmap bmp, string file) { bmp.Save(file, ImageFormat.Png); }
  static string Grab(string file, int x, int y, int w, int h) {
    if (w <= 0 || h <= 0) return "{\"err\":\"empty area\"}";
    using (var bmp = new Bitmap(w, h)) {
      using (var g = Graphics.FromImage(bmp)) g.CopyFromScreen(x, y, 0, 0, new Size(w, h));
      Save(bmp, file);
    }
    return null;
  }

  public static void Loop(uint pid) {
    target = pid;
    SetProcessDpiAwarenessContext(new IntPtr(-4)); // per-monitor v2: coordinates are physical pixels
    string line;
    while ((line = Console.In.ReadLine()) != null) {
      string res;
      try { res = Do(line.Split('\t')); } catch (Exception e) { res = "{\"err\":" + J(e.GetType().Name + ": " + e.Message) + "}"; }
      Console.Out.WriteLine(res ?? "{\"ok\":true}"); Console.Out.Flush();
    }
  }

  static string Do(string[] a) {
    switch (a[0]) {
      case "ping":
        return "{\"ok\":true,\"inputDesktop\":" + (InputDesktopOpen() ? "true" : "false") + "}";
      case "front": {
        uint p = FgPid();
        return "{\"ok\":true,\"foregroundPid\":" + p + ",\"ours\":" + (p == target ? "true" : "false") + ",\"locked\":" + (InputDesktopOpen() ? "false" : "true") + "}";
      }
      case "activate": { // hwnd: bring the probe window to the foreground
        IntPtr h = new IntPtr(long.Parse(a[1]));
        if (IsIconic(h)) ShowWindow(h, 9);
        if (FgPid() != target) {
          // the foreground lock lets only the process with the last input change the foreground: tap Alt first
          Send(new[] { Key(0x12, false), Key(0x12, true) });
          SetForegroundWindow(h); BringWindowToTop(h);
        }
        for (int i = 0; i < 50 && FgPid() != target; i++) System.Threading.Thread.Sleep(20);
        return FgPid() == target ? null : "{\"err\":\"could not bring the probe window to the foreground\"}";
      }
      case "key": { // name [ctrl|shift]: one tap, only when the probe owns the foreground
        if (FgPid() != target) return "{\"err\":\"not-frontmost: foreground pid " + FgPid() + "\"}";
        ushort vk = Vk(a[1]);
        ushort mod = a.Length > 2 ? (a[2] == "ctrl" ? (ushort)0x11 : a[2] == "shift" ? (ushort)0x10 : (ushort)0) : (ushort)0;
        INPUT[] seq = mod == 0
          ? new[] { Key(vk, false), Key(vk, true) }
          : new[] { Key(mod, false), Key(vk, false), Key(vk, true), Key(mod, true) };
        return Send(seq);
      }
      case "shot": { // file hwnd: the window's visible frame (DWM frame bounds), full size
        RECT f; int hr = DwmGetWindowAttribute(new IntPtr(long.Parse(a[2])), 9, out f, Marshal.SizeOf(typeof(RECT)));
        if (hr != 0) return "{\"err\":\"DwmGetWindowAttribute failed " + hr + "\"}";
        return Grab(a[1], f.l, f.t, f.r - f.l, f.b - f.t);
      }
      case "region": // file x y w h, physical pixels
        return Grab(a[1], int.Parse(a[2]), int.Parse(a[3]), int.Parse(a[4]), int.Parse(a[5]));
      case "uia": { // hwnd: the UI Automation tree under the window, one element per line: type|name|value
        var root = AutomationElement.FromHandle(new IntPtr(long.Parse(a[1])));
        var sb = new StringBuilder(); int n = 0;
        Walk(TreeWalker.RawViewWalker, root, sb, 0, ref n);
        return "{\"ok\":true,\"elements\":" + n + ",\"text\":" + J(sb.ToString()) + "}";
      }
      default: throw new ArgumentException("unknown op " + a[0]);
    }
  }

  static void Walk(TreeWalker w, AutomationElement e, StringBuilder sb, int depth, ref int n) {
    if (e == null || depth > 60 || n > 5000) return;
    string type = "", name = "", value = "";
    try { type = e.Current.ControlType.ProgrammaticName.Replace("ControlType.", ""); } catch { }
    try { name = e.Current.Name; } catch { }
    try { object p; if (e.TryGetCurrentPattern(ValuePattern.Pattern, out p)) value = ((ValuePattern)p).Current.Value; } catch { }
    sb.Append(type).Append('|').Append(name).Append('|').Append(value).Append('\n'); n++;
    for (var c = w.GetFirstChild(e); c != null; c = w.GetNextSibling(c)) Walk(w, c, sb, depth + 1, ref n);
  }
}
'@
[ProbeInput]::Loop($TargetPid)
