// BannerlordML.Start.exe: starts Bannerlord, or a mod loader for it, on the .NET runtime that ships with the game.
// BannerlordML.exe (Runtime.c) has loaded that runtime and calls Main with PROGRAM [ARG..]. engine.sh compiles this file.
//
// HARMONY_CORE: Harmony's folder for this runtime. Mods come with one folder for the Steam edition and often a second one for the
// Xbox edition, which runs on the same .NET as we do. Where there is a second one, its files are the right ones.
using System;
using System.Collections;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Reflection.Emit;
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
            Before(typeof(Assembly).GetMethod("LoadFrom", new[] { typeof(string) }), "BeforeLoad");
        }
        if (harmony != null) { MoreTexts(Environment.GetEnvironmentVariable("EXTRA_TEXTS")); SlowBehind(); }
        LookLikeFramework();
        Watch();
        string[] rest = new string[args.Length - 1]; Array.Copy(args, 1, rest, 0, rest.Length);
        return AppDomain.CurrentDomain.ExecuteAssembly(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, args[0]), rest);
    }

    // Has one of our methods run before one of the game's.
    static void Before(MethodInfo theirs, string ours) {
        object prefix = Activator.CreateInstance(harmony.Assembly.GetType("HarmonyLib.HarmonyMethod"), typeof(Start).GetMethod(ours));
        harmony.GetMethod("Patch").Invoke(Activator.CreateInstance(harmony, "BannerlordML"), new object[] { theirs, prefix, null, null, null });
    }

    // EXTRA_TEXTS: a folder with translations of mods, laid out like a mod. The game reads the languages of all modules in one go, and
    // this one goes first, so what a mod says itself counts. It is no module: neither the module list nor a save knows of it.
    static string texts;
    static void MoreTexts(string folder) {
        if (string.IsNullOrEmpty(folder) || !Directory.Exists(folder)) return;
        try {
            Assembly a = Assembly.LoadFrom(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "TaleWorlds.Localization.dll"));
            texts = folder; Before(a.GetType("TaleWorlds.Localization.LocalizedTextManager").GetMethod("LoadLocalizationXmls"), "BeforeTexts");
        } catch (Exception e) { Console.Error.WriteLine("@no-texts " + e.Message); }
    }
    public static void BeforeTexts(ref string[] __0) {
        if (__0 == null) return;
        var all = new string[__0.Length + 1]; all[0] = texts; Array.Copy(__0, 0, all, 1, __0.Length); __0 = all;
    }

    // Nobody sees the game while another program is in front, or not all of it. It then draws 30 frames a second, which takes much less
    // power. More would be saved with fewer, but a battle that goes on needs its steps.
    static volatile bool behind;
    static bool slows;
    static readonly Stopwatch clock = Stopwatch.StartNew();
    static long lastTick;
    static void SlowBehind() {
        try {
            MethodInfo tick = Assembly.LoadFrom(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "TaleWorlds.DotNet.dll")).GetType("TaleWorlds.DotNet.Managed").GetMethod("ApplicationTick", BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic);
            Before(tick, "BeforeTick"); slows = true;
        } catch (Exception e) { Console.Error.WriteLine("@no-pause " + e.Message); }
    }
    public static void BeforeTick() {
        if (behind) { long wait = 33 - (clock.ElapsedMilliseconds - lastTick); if (wait > 0 && wait <= 33) Thread.Sleep((int)wait); }
        lastTick = clock.ElapsedMilliseconds;
    }

    // On ".NET 6" the game loads whatever a module refers to from its own folder, where the Steam edition does not have it: "Cannot load".
    // On ".NET Framework" it leaves that to the runtime. After Harmony, which asks the same question and needs the true answer.
    static void LookLikeFramework() {
        if (RuntimeInformation.FrameworkDescription.StartsWith(".NET Framework")) return;
        foreach (FieldInfo f in typeof(RuntimeInformation).GetFields(BindingFlags.Static | BindingFlags.NonPublic))
            if (f.FieldType == typeof(string) && f.Name.IndexOf("frameworkDescription", StringComparison.OrdinalIgnoreCase) >= 0) f.SetValue(null, ".NET Framework 4.8");
    }

    // ---- One after the other ----
    // The campaign map draws what is left of battles on several threads at once. Each looks whether the banner it needs is there already
    // and adds it if not. Two of them adding the same one end the game, right after a save has loaded: 4 of 6 times with a save of ours.
    // Everything else on the map that needs a banner waits for its turn. The game hands out all such work through one object, so ours
    // stands in front of it, passes the rest on and does this one piece of work itself.
    static FieldInfo driver;
    static Type inFront;
    static void TakeTurns() {
        if (inFront == typeof(Start)) return;      // it did not work, or the game has changed
        try {
            if (driver == null) {
                foreach (Assembly a in AppDomain.CurrentDomain.GetAssemblies()) if (!a.IsDynamic && a.GetName().Name == "TaleWorlds.Library") driver = a.GetType("TaleWorlds.Library.TWParallel", true).GetField("_parallelDriver", BindingFlags.Static | BindingFlags.NonPublic);
                if (driver == null) return;
            }
            object theirs = driver.GetValue(null); if (theirs == null || theirs.GetType() == inFront || theirs.GetType().Name == "DefaultParallelDriver") return;
            if (inFront == null) inFront = Front(driver.FieldType);
            driver.SetValue(null, Activator.CreateInstance(inFront, theirs)); Write("@turns\n");
        } catch (Exception e) { inFront = typeof(Start); Write("@no-turns " + e.Message + "\n"); }
    }

    // A class that has everything the game's interface asks for, written here because a later version of the game may ask for more.
    static Type Front(Type face) {
        TypeBuilder t = AssemblyBuilder.DefineDynamicAssembly(new AssemblyName("BannerlordML.Turns"), AssemblyBuilderAccess.Run).DefineDynamicModule("Turns").DefineType("Turns", TypeAttributes.Public, typeof(object), new[] { face });
        FieldBuilder theirs = t.DefineField("theirs", face, FieldAttributes.Private);
        ILGenerator c = t.DefineConstructor(MethodAttributes.Public, CallingConventions.Standard, new[] { face }).GetILGenerator();
        c.Emit(OpCodes.Ldarg_0); c.Emit(OpCodes.Call, typeof(object).GetConstructor(Type.EmptyTypes)); c.Emit(OpCodes.Ldarg_0); c.Emit(OpCodes.Ldarg_1); c.Emit(OpCodes.Stfld, theirs); c.Emit(OpCodes.Ret);
        foreach (MethodInfo m in face.GetMethods()) {
            Type[] p = Array.ConvertAll(m.GetParameters(), x => x.ParameterType);
            ILGenerator g = t.DefineMethod(m.Name, MethodAttributes.Public | MethodAttributes.Virtual | MethodAttributes.Final | MethodAttributes.HideBySig | MethodAttributes.NewSlot, m.ReturnType, p).GetILGenerator();
            // from, to, what to do with a part of it
            MethodInfo work = p.Length > 2 && p[0] == typeof(int) && p[1] == typeof(int) && typeof(Delegate).IsAssignableFrom(p[2]) ? p[2].GetMethod("Invoke") : null;
            if (m.ReturnType == typeof(void) && work != null && work.ReturnType == typeof(void) && Array.TrueForAll(work.GetParameters(), x => x.ParameterType == typeof(int)) && work.GetParameters().Length == 2) {
                Label rest = g.DefineLabel(); g.Emit(OpCodes.Ldarg_3); g.Emit(OpCodes.Call, typeof(Start).GetMethod("Alone")); g.Emit(OpCodes.Brfalse, rest);
                g.Emit(OpCodes.Ldarg_3); g.Emit(OpCodes.Ldarg_1); g.Emit(OpCodes.Ldarg_2); g.Emit(OpCodes.Callvirt, work); g.Emit(OpCodes.Ret); g.MarkLabel(rest);
            }
            g.Emit(OpCodes.Ldarg_0); g.Emit(OpCodes.Ldfld, theirs); for (int i = 1; i <= p.Length; i++) g.Emit(OpCodes.Ldarg, (short)i); g.Emit(OpCodes.Callvirt, m); g.Emit(OpCodes.Ret);
        }
        return t.CreateType();
    }
    static readonly ConcurrentDictionary<Type, bool> alone = new ConcurrentDictionary<Type, bool>();
    public static bool Alone(Delegate work) {
        object of = work.Target; return of != null && alone.GetOrAdd(of.GetType(), t => { while (t.DeclaringType != null) t = t.DeclaringType; return t.Name == "BattleWreckagesVisualManager"; });
    }

    public static bool BeforeLoad(ref string assemblyFile, ref Assembly __result) {
        if (string.IsNullOrEmpty(assemblyFile)) return true;
        AssemblyName wanted = NameOf(assemblyFile); string folder = Path.GetDirectoryName(assemblyFile); if (wanted == null) return true;
        if (!string.IsNullOrEmpty(folder) && string.Equals(Path.GetFileName(folder), Steam, StringComparison.OrdinalIgnoreCase)) {
            string other = Path.Combine(Path.GetDirectoryName(folder), Xbox, Path.GetFileName(assemblyFile)); AssemblyName name = File.Exists(other) ? NameOf(other) : null;
            // Not an older one: some authors stop looking after their second folder
            if (name != null && name.Name == wanted.Name && name.Version >= wanted.Version) assemblyFile = other;
        }
        // Several mods bring the same library. .NET Framework answers with the one it has, .NET 6 with an error.
        foreach (Assembly a in AppDomain.CurrentDomain.GetAssemblies()) {
            if (a.IsDynamic || !IsShared(a)) continue; AssemblyName here = a.GetName();
            if (here.Name != wanted.Name || (here.CultureName ?? "") != (wanted.CultureName ?? "")) continue;
            if (here.Version < wanted.Version) Write("@older " + here.Name + " " + here.Version + " is in use, " + wanted.Version + " was asked for\n");
            __result = a; return false;
        }
        return true;
    }
    static AssemblyName NameOf(string file) { try { return AssemblyName.GetAssemblyName(Path.GetFullPath(file)); } catch { return null; } }
    // Assembly.LoadFile gives a mod a private copy, which is no answer for anybody else. The type is newer than the compiler's library.
    static readonly Type contexts = Type.GetType("System.Runtime.Loader.AssemblyLoadContext");
    static readonly object shared = contexts == null ? null : contexts.GetProperty("Default").GetValue(null, null);
    static readonly MethodInfo contextOf = contexts == null ? null : contexts.GetMethod("GetLoadContext", new[] { typeof(Assembly) });
    static bool IsShared(Assembly a) { return contextOf == null || contextOf.Invoke(null, new object[] { a }) == shared; }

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
            lock (thrown) { List<Exception> l; if (!thrown.TryGetValue(t, out l)) thrown[t] = l = new List<Exception>(); if (l.Count == 32) l.RemoveAt(0); l.Add(e.Exception); }
        };
        AppDomain.CurrentDomain.UnhandledException += (s, e) => { Report(e.ExceptionObject as Exception, null); TerminateProcess(GetCurrentProcess(), 1); };
        var thread = new Thread(() => {
            while (true) {
                Thread.Sleep(400); uint process, owner; TakeTurns();
                GetWindowThreadProcessId(GetForegroundWindow(), out process); bool now = process != GetCurrentProcessId();
                if (now != behind) { behind = now; if (slows) Write(now ? "@behind\n" : "@front\n"); }      // PlaySession.swift leaves that time out
                IntPtr box = FindWindow(null, "*_*"); if (box == IntPtr.Zero) continue;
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

    static void Write(string text) { byte[] bytes = Encoding.UTF8.GetBytes(text); uint written; WriteFile(log, bytes, (uint)bytes.Length, out written, IntPtr.Zero); }

    static void Report(Exception e, string code) {
        Write("[ERROR] FATAL UNHANDLED EXCEPTION: " + (e != null ? e.ToString() : "Bannerlord's engine crashed" + (code == null ? "" : " (" + code + ")")) + "\n");
        // Harmony may still hold the lock this needs when it was Harmony that failed
        if (e != null && harmony != null) { var t = new Thread(() => { try { Write(Patches(e)); } catch { } }); t.IsBackground = true; t.Start(); t.Join(2000); }
    }

    // A mod that rewrote one of the game's methods does not show up in the trace, only the method does. Harmony knows who it was.
    // Mods that hang something before or after a method are in the trace themselves when that fails. Further down it says little.
    static string Patches(Exception e) {
        var text = new StringBuilder(); var done = new HashSet<string>(); while (e.InnerException != null) e = e.InnerException;
        MethodInfo original = harmony.GetMethod("GetOriginalMethodFromStackframe"), info = harmony.GetMethod("GetPatchInfo"); if (original == null || info == null) return "";
        StackFrame[] frames = new StackTrace(e).GetFrames() ?? new StackFrame[0];
        for (int i = 0; i < frames.Length; i++) {
            var method = original.Invoke(null, new object[] { frames[i] }) as MethodBase; object all = method == null ? null : info.Invoke(null, new object[] { method }); if (all == null) continue;
            foreach (string kind in new[] { "Transpilers", "Prefixes", "Postfixes", "Finalizers" })
                foreach (object p in (IEnumerable)all.GetType().GetField(kind).GetValue(all)) {
                    var by = (MethodInfo)p.GetType().GetProperty("PatchMethod").GetValue(p, null); if (by == null || by.DeclaringType == null) continue;
                    string who = by.DeclaringType.Assembly.GetName().Name; if (who == "BannerlordML.Start" || who.StartsWith("Bannerlord.BLSE")) continue;
                    if (done.Add(who + method)) text.Append(i < 3 && kind == "Transpilers" ? "   rewritten by " : "   also changed by ").Append(who).Append(" in ").Append(method.DeclaringType).Append(".").Append(method.Name).Append("\n");
                }
        }
        return text.ToString();
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "FindWindowW")] static extern IntPtr FindWindow(string kind, string title);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("kernel32.dll")] static extern uint GetCurrentProcessId();
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int which);
    [DllImport("kernel32.dll")] static extern bool DuplicateHandle(IntPtr from, IntPtr handle, IntPtr to, out IntPtr copy, uint access, bool inherit, uint options);
    [DllImport("kernel32.dll")] static extern bool WriteFile(IntPtr file, byte[] bytes, uint count, out uint written, IntPtr overlapped);
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr process, uint code);
}
