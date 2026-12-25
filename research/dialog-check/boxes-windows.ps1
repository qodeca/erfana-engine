# Windows counter of the dialog test (issues #16 and #61): prints how many dialog boxes of one process are on the screen.
# A box is a visible top-level window of the class #32770, the class of Windows' own dialog boxes.
#   powershell -NoProfile -ExecutionPolicy Bypass -File research\dialog-check\boxes-windows.ps1 -ProcessId <pid of the Electron main process> [-Close]
# -Close also asks each counted box to close (WM_CLOSE), to clean up between two cases. The number is the one before that.
# It must run in the session of the app and on the same desktop: from another desktop of that session it prints 0. If the windows cannot be listed, it stops with an error and prints no number.
param([Parameter(Mandatory)][ValidateRange(1, [int]::MaxValue)][int]$ProcessId, [switch]$Close)
$ErrorActionPreference = 'Stop'
$app = Get-Process -Id $ProcessId   # stops when there is no such process: 0 boxes would look like a closed box
if (-not $app.Handle) { throw "cannot open process $ProcessId" }   # the open handle keeps Windows from giving this id to another process
$session = (Get-Process -Id $PID).SessionId
if ($app.SessionId -ne $session) { throw "process $ProcessId runs in session $($app.SessionId), this script in session ${session}: its windows cannot be seen from here" }
Add-Type @'
using System; using System.ComponentModel; using System.Runtime.InteropServices; using System.Text;
public static class DialogBoxes {
  delegate bool Each(IntPtr window, IntPtr unused);
  [DllImport("user32.dll", SetLastError = true)] static extern bool EnumWindows(Each each, IntPtr unused);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int size);
  [DllImport("user32.dll", SetLastError = true)] static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
  public static int Count(uint wanted, bool close) {
    int boxes = 0; bool refused = false;
    bool listed = EnumWindows((window, unused) => {
      uint process; GetWindowThreadProcessId(window, out process);
      if (process != wanted || !IsWindowVisible(window)) return true;
      var name = new StringBuilder(16); GetClassName(window, name, name.Capacity);
      if (name.ToString() != "#32770") return true;
      boxes++;
      if (close && !PostMessage(window, 0x10 /* WM_CLOSE */, IntPtr.Zero, IntPtr.Zero) && Marshal.GetLastWin32Error() == 5) refused = true;
      return true;
    }, IntPtr.Zero);
    if (!listed) throw new Win32Exception(Marshal.GetLastWin32Error());
    if (refused) throw new Win32Exception(5, "Windows refused to close a box (does the app run as administrator?)");
    return boxes;
  }
}
'@
$boxes = [DialogBoxes]::Count($ProcessId, $Close)
if ($app.HasExited) { throw "process $ProcessId ended during the count" }
$boxes
