// Explorer Order for VLC - launcher. Copyright (C) 2026 Joncas0
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Windows runs "ExplorerOrder.exe <vlc.exe> <video>" when a video is opened. This reads the
// file order shown in Explorer, writes it to explorer-order.txt, and lets VLC (explorer_order.lua) play it.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.VisualBasic.FileIO; // the Recycle Bin

[assembly: AssemblyTitle("Explorer Order (plays in VLC)")] // the name Windows shows in the Open with list

public static class ExplorerOrder
{
    // install.ps1 reads this list to know which types to connect to this program.
    public static readonly HashSet<string> VideoTypes = new HashSet<string>((
        ".3g2 .3gp .3gp2 .3gpp .amv .asf .avi .bik .divx .drc .dv .dvr-ms .evo .f4v .flv .gvi .gxf .m1v .m2t .m2ts " +
        ".m2v .m4v .mkv .mov .mp2v .mp4 .mp4v .mpe .mpeg .mpeg1 .mpeg2 .mpeg4 .mpg .mpv2 .mts .mtv .mxf .nsv .nuv " +
        ".ogm .ogv .ogx .rec .rm .rmvb .rpl .thp .tod .tp .ts .tts .vob .vro .webm .wmv .wtv .xesc").Split(' '));

    const uint Selection = 1, AllView = 2, ViewOrder = 0x80000000; // SVGIO_*

    [STAThread]
    static void Main(string[] args)
    {
        string data = Path.Combine(Environment.GetEnvironmentVariable("APPDATA"), "vlc");
        if (args.Length == 1 && args[0] == "--stay") // started by explorer_keys.lua: VLC was opened another way
        {
            StayWhileVlcRuns(data);
            return;
        }
        if (args.Length != 2) return;
        string vlc = args[0], video = args[1];
        try
        {
            // "Open with" also sends music and other files here; those play the normal way.
            if (IsVideo(video) && ScriptIsOn(vlc, data))
            {
                string[] order = FilesInExplorerOrder(video);
                if (order.Length == 0) return; // another launch of this multi-selection does the work
                if (PlayInOrder(vlc, Path.Combine(data, "explorer-order.txt"), order, video))
                {
                    StayWhileVlcRuns(data);
                    return;
                }
            }
        }
        catch (Exception e) { Trace.WriteLine("ExplorerOrder: " + e); }

        // Whatever went wrong above, the opened video must still play.
        Process.Start(vlc, "--started-from-file \"" + video + "\"");
        StayWhileVlcRuns(data);
    }

    /// Stays in the background while VLC runs, and does what the Delete and 4 keys ask for
    /// (explorer_keys.lua). Done here, no command window pops up. One copy is enough.
    static void StayWhileVlcRuns(string data)
    {
        string deleted = Path.Combine(data, "explorer-order-delete.txt");
        string select = Path.Combine(data, "explorer-order-select.txt");
        bool first;
        using (new Mutex(true, @"Local\ExplorerOrderHelper", out first))
        {
            if (!first) return;
            Process vlc = null;
            do
            {
                try { Recycle(deleted); ToggleSelections(select, Path.Combine(data, "explorer-order-message.txt")); }
                catch (Exception e) { Trace.WriteLine("ExplorerOrder: " + e); } // e.g. an Explorer window closed meanwhile; keep going
                // Waiting on one VLC is much lighter than listing all programs four times a second.
                if (vlc == null || vlc.WaitForExit(250)) vlc = RunningVlcs().FirstOrDefault();
            }
            while (vlc != null);
            Recycle(deleted); // VLC is closed, so no file is locked any more
        }
    }

    /// Moves the files that explorer_keys.lua listed to the Recycle Bin. A file that VLC still has
    /// open stays listed for the next time.
    static void Recycle(string list)
    {
        string work = list + ".work"; // taken out of VLC's way, so it can keep adding files
        try
        {
            if (File.Exists(list) && !File.Exists(work)) File.Move(list, work);
            if (!File.Exists(work)) return;
            string[] left = File.ReadAllLines(work).Where(f => File.Exists(f) && !TryRecycle(f)).ToArray();
            if (left.Length == 0) File.Delete(work);
            else File.WriteAllLines(work, left);
        }
        catch (IOException) { } // VLC is writing the list; next time
    }

    /// For each file that explorer_keys.lua listed: selects it in the Explorer window of its folder,
    /// or unselects it when it is selected, like Ctrl+click. Writes the result for VLC to show.
    static void ToggleSelections(string list, string message)
    {
        if (!File.Exists(list)) return;
        string work = list + ".work";
        try { File.Move(list, work); } catch (IOException) { return; } // VLC is writing the list; next time
        string[] files = File.ReadAllLines(work);
        File.Delete(work);
        foreach (string file in files) File.WriteAllText(message, ToggleSelection(file));
    }

    static string ToggleSelection(string file)
    {
        foreach (object view in FolderViews(Path.GetDirectoryName(file)))
        {
            object item = Call(Get(view, "Folder"), "ParseName", Path.GetFileName(file));
            if (item == null) return "Not found in Explorer";
            bool selected = SelectedPaths(view).Any(f => Same(f, file));
            Call(view, "SelectItem", item, selected ? 0 : 1); // 0 = unselect, 1 = add to the selection; no focus, no scrolling
            return selected ? "Unselected in Explorer" : "Selected in Explorer";
        }
        return "Open its folder in Explorer first";
    }

    /// The open Explorer windows and tabs that show this folder.
    static IEnumerable<object> FolderViews(string folder)
    {
        var windows = (IShellWindows)Activator.CreateInstance(
            Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39")));
        for (int i = 0; i < windows.Count; i++)
        {
            object view = null;
            try
            {
                view = Get(windows.Item(i), "Document");
                if (!Same((string)Get(Get(Get(view, "Folder"), "Self"), "Path"), folder)) view = null;
            }
            catch (COMException) { } // a window that is closing or is not a folder
            catch (InvalidCastException) { }
            if (view != null) yield return view;
        }
    }

    static List<string> SelectedPaths(object view)
    {
        object selection = Call(view, "SelectedItems");
        var paths = new List<string>();
        for (int n = 0, count = (int)Get(selection, "Count"); n < count; n++)
            paths.Add((string)Get(Call(selection, "Item", n), "Path"));
        return paths;
    }

    // Explorer's scripting objects, the same ones PowerShell and VBScript use.
    static object Get(object target, string name) { return target.GetType().InvokeMember(name, BindingFlags.GetProperty, null, target, null); }
    static object Call(object target, string name, params object[] args) { return target.GetType().InvokeMember(name, BindingFlags.InvokeMethod, null, target, args); }

    static bool TryRecycle(string file)
    {
        try { using (File.Open(file, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) { } }
        catch (IOException) { return false; } // VLC still has it open
        // Explorer may clear its selection when a file leaves the folder, so put the selection back.
        var kept = new List<string>();
        foreach (object view in FolderViews(Path.GetDirectoryName(file)))
            kept.AddRange(SelectedPaths(view).Where(f => !Same(f, file)));
        FileSystem.DeleteFile(file, UIOption.OnlyErrorDialogs, RecycleOption.SendToRecycleBin);
        Thread.Sleep(300); // let Explorer notice the change first
        foreach (object view in FolderViews(Path.GetDirectoryName(file)))
        {
            object folder = Get(view, "Folder");
            var now = SelectedPaths(view);
            foreach (string f in kept.Where(k => !now.Any(n => Same(n, k))))
            {
                object item = Call(folder, "ParseName", Path.GetFileName(f));
                if (item != null) Call(view, "SelectItem", item, 1);
            }
        }
        return true;
    }

    /// False after the user resets VLC's preferences, restores an old copy of them, or moves to VLC 4.
    static bool ScriptIsOn(string vlc, string data)
    {
        string settings = File.ReadAllText(Path.Combine(data, "vlcrc"));
        return FileVersionInfo.GetVersionInfo(vlc).ProductMajorPart == 3
            && File.Exists(Path.Combine(data, @"lua\intf\explorer_order.lua"))
            && Regex.IsMatch(settings, @"(?m)^extraintf=.*luaintf\{intf=explorer_order\}");
    }

    static Process[] RunningVlcs()
    {
        int session = Process.GetCurrentProcess().SessionId; // ignore VLC of other signed-in users
        return Process.GetProcessesByName("vlc").Where(p => p.SessionId == session).ToArray();
    }

    /// VLC sometimes keeps running after its window was closed. It would take every video that is opened
    /// and show nothing, so it is ended here. True when this VLC is gone.
    static bool EndIfHung(Process p, string vlc)
    {
        if (p.HasExited) return true;
        if (HasQtWindow(p.Id) || (DateTime.Now - p.StartTime).TotalSeconds < 10) return false; // open, or still starting
        // Only a VLC that had a window: not one that converts a file from the command line, and not another copy.
        if (!Same(p.MainModule.FileName, vlc) ||
            !p.Modules.Cast<ProcessModule>().Any(m => Same(m.ModuleName, "libqt_plugin.dll"))) return false;
        if (!p.WaitForExit(1000)) p.Kill(); // it may just be closing
        p.WaitForExit();
        return true;
    }

    /// Also true when VLC is minimized to the tray: its windows are then hidden, not gone.
    static bool HasQtWindow(int process)
    {
        bool found = false;
        EnumWindows((window, _) =>
        {
            int owner;
            GetWindowThreadProcessId(window, out owner);
            var name = new StringBuilder(32);
            if (owner == process && GetClassName(window, name, name.Capacity) > 0) found = name.ToString().StartsWith("Qt");
            return !found;
        }, IntPtr.Zero);
        return found;
    }

    static bool PlayInOrder(string vlc, string queue, string[] order, string video)
    {
        int start = Array.FindIndex(order, f => Same(f, video)) + 1;
        if (start == 0) return false;
        bool running = false;
        foreach (Process p in RunningVlcs()) if (!EndIfHung(p, vlc)) running = true;

        string temp = queue + "." + Process.GetCurrentProcess().Id;
        File.WriteAllLines(temp, new[] { start.ToString() }.Concat(order)); // UTF-8, no BOM
        File.Delete(queue);
        File.Move(temp, queue); // VLC never sees a half-written file

        AllowSetForegroundWindow(-1); // let VLC come to the front
        if (!running) Process.Start(vlc);

        // VLC deletes the file when it takes it. Starting VLC can take long on a slow disk.
        var waited = Stopwatch.StartNew();
        while (waited.Elapsed.TotalSeconds < (running ? 5 : 60))
        {
            if (!File.Exists(queue)) return true;
            Thread.Sleep(50);
        }
        File.Delete(queue);
        return false;
    }

    /// Videos in the order Explorer shows them. Empty when several files were opened
    /// together and this is not the first one.
    public static string[] FilesInExplorerOrder(string video)
    {
        IntPtr foreground = GetForegroundWindow();
        string[] best = null;
        var windows = (IShellWindows)Activator.CreateInstance(
            Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39")));
        for (int i = 0; i < windows.Count; i++)
        {
            try
            {
                var provider = windows.Item(i) as IServiceProvider;
                if (provider == null) continue;
                Guid service = new Guid("4C96BE40-915C-11CF-99D3-00AA004AE837"); // SID_STopLevelBrowser
                Guid browserId = typeof(IShellBrowser).GUID;
                var browser = (IShellBrowser)provider.QueryService(ref service, ref browserId);
                var view = (IFolderView)browser.QueryActiveShellView();

                // The opened file is always selected in the window it was opened from.
                string[] selected = Paths(view, Selection);
                if (!selected.Any(f => Same(f, video))) continue;

                bool inFront = GetAncestor(browser.GetWindow(), 2) == foreground;
                if (best != null && !inFront) continue;
                if (selected.Length > 1) best = Same(selected[0], video) ? selected : new string[0];
                else best = Paths(view, AllView);
                if (inFront) break;
            }
            catch (COMException) { } // a window that is closing or is not a file list
            catch (InvalidCastException) { }
        }
        if (best != null) return best;

        // Not opened from an Explorer window: whole folder, by name, the way Explorer sorts names.
        string[] files = Directory.GetFiles(Path.GetDirectoryName(video)).Where(IsVideo).ToArray();
        Array.Sort(files, StrCmpLogicalW);
        return files;
    }

    static string[] Paths(IFolderView view, uint which)
    {
        Guid id = typeof(IShellItemArray).GUID;
        IShellItemArray items;
        if (view.Items(which | ViewOrder, ref id, out items) != 0) return new string[0]; // nothing selected
        var paths = new List<string>();
        for (uint i = 0, n = items.GetCount(); i < n; i++)
        {
            string path;
            if (items.GetItemAt(i).GetDisplayName(0x80058000, out path) == 0) paths.Add(path); // SIGDN_FILESYSPATH
        }
        return paths.Where(IsVideo).ToArray();
    }

    static bool IsVideo(string path) { return VideoTypes.Contains(Path.GetExtension(path).ToLowerInvariant()); }

    static bool Same(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }

    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr window, uint flags);
    [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int processId);
    delegate bool WindowCallback(IntPtr window, IntPtr info);
    [DllImport("user32.dll")] static extern bool EnumWindows(WindowCallback callback, IntPtr info);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int size);
    [DllImport("shlwapi.dll", CharSet = CharSet.Unicode)] static extern int StrCmpLogicalW(string a, string b);

    // Only the first methods of each COM interface are declared; the order must match Windows.
    [ComImport, Guid("85CB6900-4D95-11CF-960C-0080C7F4EE85"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
    interface IShellWindows
    {
        int Count { get; }
        [return: MarshalAs(UnmanagedType.IDispatch)] object Item(object index);
    }

    [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IServiceProvider
    {
        [return: MarshalAs(UnmanagedType.IUnknown)] object QueryService(ref Guid service, ref Guid id);
    }

    [ComImport, Guid("000214E2-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellBrowser
    {
        IntPtr GetWindow();
        void ContextSensitiveHelp(); void InsertMenusSB(); void SetMenuSB(); void RemoveMenusSB();
        void SetStatusTextSB(); void EnableModelessSB(); void TranslateAcceleratorSB(); void BrowseObject();
        void GetViewStateStream(); void GetControlWindow(); void SendControlMsg();
        [return: MarshalAs(UnmanagedType.IUnknown)] object QueryActiveShellView();
    }

    [ComImport, Guid("CDE725B0-CCC9-4519-917E-325D72FAB4CE"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IFolderView
    {
        void GetCurrentViewMode(); void SetCurrentViewMode(); void GetFolder(); void Item(); void ItemCount();
        [PreserveSig] int Items(uint flags, ref Guid id, out IShellItemArray items);
    }

    [ComImport, Guid("B63EA76D-1F85-456F-A19C-48159EFA858B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellItemArray
    {
        void BindToHandler(); void GetPropertyStore(); void GetPropertyDescriptionList(); void GetAttributes();
        uint GetCount();
        IShellItem GetItemAt(uint index);
    }

    [ComImport, Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellItem
    {
        void BindToHandler(); void GetParent();
        [PreserveSig] int GetDisplayName(uint kind, [MarshalAs(UnmanagedType.LPWStr)] out string name);
    }
}
