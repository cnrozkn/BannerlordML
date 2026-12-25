// BannerlordML.Start.exe: starts Bannerlord, or a mod loader for it, on the .NET runtime that ships with the game.
// BannerlordML.exe (Runtime.c) has loaded that runtime and calls Main with PROGRAM [ARG..]. engine.sh compiles this file.
//
// HARMONY_CORE: Harmony's folder for this runtime. Mods come with one folder for the Steam edition and often a second one for the
// Xbox edition, which runs on the same .NET as we do. Where there is a second one, its files are the right ones.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.ExceptionServices;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class Start {
    const string Steam = "Win64_Shipping_Client", Xbox = "Gaming.Desktop.x64_Shipping_Client";
    static Type harmony;

    static int Main(string[] args) {
        string folder = Environment.GetEnvironmentVariable("HARMONY_CORE");
        if (!string.IsNullOrEmpty(folder)) {
            foreach (string file in Directory.GetFiles(folder, "*.dll")) if (!Path.GetFileName(file).StartsWith("Bannerlord.")) Assembly.LoadFrom(file);
            harmony = Type.GetType("HarmonyLib.Harmony, 0Harmony");
            Type patch = harmony.Assembly.GetType("HarmonyLib.HarmonyMethod");
            object before = Activator.CreateInstance(patch, typeof(Start).GetMethod("BeforeLoad"));
            object me = Activator.CreateInstance(harmony, "BannerlordML");
            harmony.GetMethod("Patch").Invoke(me, new object[] { typeof(Assembly).GetMethod("LoadFrom", new[] { typeof(string) }), before, null, null, null });
        }
        LookLikeFramework();
        Watch();
        string[] rest = new string[args.Length - 1]; Array.Copy(args, 1, rest, 0, rest.Length);
        return AppDomain.CurrentDomain.ExecuteAssembly(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, args[0]), rest);
    }

    // On ".NET 6" the game loads whatever a module refers to from its own folder, where the Steam edition does not have it: "Cannot load".
    // On ".NET Framework" it leaves that to the runtime. After Harmony, which asks the same question and needs the true answer.
    static void LookLikeFramework() {
        if (RuntimeInformation.FrameworkDescription.StartsWith(".NET Framework")) return;
        foreach (FieldInfo f in typeof(RuntimeInformation).GetFields(BindingFlags.Static | BindingFlags.NonPublic))
            if (f.FieldType == typeof(string) && f.Name.IndexOf("frameworkDescription", StringComparison.OrdinalIgnoreCase) >= 0) f.SetValue(null, ".NET Framework 4.8");
    }

    public static bool BeforeLoad(ref string assemblyFile, ref Assembly __result) {
        if (string.IsNullOrEmpty(assemblyFile)) return true;
        string folder = Path.GetDirectoryName(assemblyFile), name = Path.GetFileNameWithoutExtension(assemblyFile);
        if (!string.IsNullOrEmpty(folder) && string.Equals(Path.GetFileName(folder), Steam, StringComparison.OrdinalIgnoreCase)) {
            string other = Path.Combine(Path.GetDirectoryName(folder), Xbox, Path.GetFileName(assemblyFile));
            if (File.Exists(other)) assemblyFile = other;
        }
        // Several mods bring the same library. .NET Framework answers with the one it has, .NET 6 with an error.
        foreach (Assembly a in AppDomain.CurrentDomain.GetAssemblies()) if (!a.IsDynamic && a.GetName().Name == name) { __result = a; return false; }
        return true;
    }

    // ---- Crashes ----
    // The game's engine catches what nobody else does, and asks in a box whether to send it to TaleWorlds. The box belongs to the
    // thread that crashed, so the last exception of that thread is the reason. It goes to the log, where the app looks for it,
    // in the words Wine Mono uses, and the game ends instead of waiting for an answer.
    static readonly Dictionary<uint, List<Exception>> thrown = new Dictionary<uint, List<Exception>>();
    static IntPtr log;      // a handle of our own: the game closes the one it was started with

    static void Watch() {
        DuplicateHandle(GetCurrentProcess(), GetStdHandle(-12), GetCurrentProcess(), out log, 0, false, 2);
        AppDomain.CurrentDomain.FirstChanceException += (s, e) => {
            uint t = GetCurrentThreadId();
            lock (thrown) { List<Exception> l; if (!thrown.TryGetValue(t, out l)) thrown[t] = l = new List<Exception>(); if (l.Count == 6) l.RemoveAt(0); l.Add(e.Exception); }
        };
        AppDomain.CurrentDomain.UnhandledException += (s, e) => { Report(e.ExceptionObject as Exception, null); TerminateProcess(GetCurrentProcess(), 1); };
        var thread = new Thread(() => {
            while (true) {
                Thread.Sleep(400);
                IntPtr box = FindWindow(null, "*_*"); uint process, owner; if (box == IntPtr.Zero) continue;
                owner = GetWindowThreadProcessId(box, out process); if (process != GetCurrentProcessId()) continue;
                string code = Code(process); Report(code == null || code.EndsWith("E0434352", StringComparison.OrdinalIgnoreCase) ? Last(owner) : null, code);
                TerminateProcess(GetCurrentProcess(), 1);
            }
        });
        thread.IsBackground = true; thread.Start();
    }

    // The engine collects traces for its own report before it asks, and that fails with exceptions of its own.
    static Exception Last(uint thread) {
        lock (thrown) { List<Exception> l; if (thrown.TryGetValue(thread, out l)) for (int i = l.Count - 1; i >= 0; i--) if ((l[i].StackTrace ?? "").IndexOf("TaleWorlds.DotNet.Managed.GetStackTrace") < 0) return l[i]; }
        return null;
    }

    // The engine's own log names the kind of crash. 0xE0434352 is an exception from .NET.
    static string Code(uint process) {
        try {
            string log = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Mount and Blade II Bannerlord", "logs", "rgl_log_" + process + ".txt");
            using (var r = new StreamReader(new FileStream(log, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))) {
                string all = r.ReadToEnd(), key = "Unhandled Exception Code "; int i = all.LastIndexOf(key); if (i < 0) return null;
                i += key.Length; int end = all.IndexOf(' ', i); return end < 0 ? null : all.Substring(i, end - i);
            }
        } catch { return null; }
    }

    static void Report(Exception e, string code) {
        var text = new StringBuilder("[ERROR] FATAL UNHANDLED EXCEPTION: ");
        if (e == null) text.Append("Bannerlord's engine crashed").Append(code == null ? "" : " (" + code + ")");
        else {
            text.Append(e);
            try { Patches(e, text); } catch { }
        }
        byte[] bytes = Encoding.UTF8.GetBytes(text.Append("\n").ToString()); uint written; WriteFile(log, bytes, (uint)bytes.Length, out written, IntPtr.Zero);
    }

    // A mod that changes one of the game's methods does not show up in the trace, only the method does. Harmony knows whose change it was.
    static void Patches(Exception e, StringBuilder text) {
        if (harmony == null) return;
        MethodInfo original = harmony.GetMethod("GetOriginalMethodFromStackframe"), info = harmony.GetMethod("GetPatchInfo");
        var done = new HashSet<string>(); if (original == null || info == null) return;
        for (int depth = 0; e != null && depth < 8; e = e.InnerException, depth++)
            foreach (StackFrame frame in new StackTrace(e).GetFrames() ?? new StackFrame[0]) {
                var method = original.Invoke(null, new object[] { frame }) as MethodBase; object all = method == null ? null : info.Invoke(null, new object[] { method }); if (all == null) continue;
                foreach (string kind in new[] { "Transpilers", "Prefixes", "Postfixes", "Finalizers" })
                    foreach (object p in (IEnumerable)all.GetType().GetField(kind).GetValue(all)) {
                        var by = (MethodInfo)p.GetType().GetProperty("PatchMethod").GetValue(p, null); if (by == null || by.DeclaringType == null) continue;
                        string who = by.DeclaringType.Assembly.GetName().Name, line = "   patched by " + who + " in " + method.DeclaringType + "." + method.Name;
                        if (who != "BannerlordML.Start" && !who.StartsWith("Bannerlord.BLSE") && done.Add(line)) text.Append("\n").Append(line);
                    }
            }
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "FindWindowW")] static extern IntPtr FindWindow(string kind, string title);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("kernel32.dll")] static extern uint GetCurrentProcessId();
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int which);
    [DllImport("kernel32.dll")] static extern bool DuplicateHandle(IntPtr from, IntPtr handle, IntPtr to, out IntPtr copy, uint access, bool inherit, uint options);
    [DllImport("kernel32.dll")] static extern bool WriteFile(IntPtr file, byte[] bytes, uint count, out uint written, IntPtr overlapped);
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr process, uint code);
}
