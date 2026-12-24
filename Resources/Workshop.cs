// Asks the running Steam to subscribe to Workshop mods or to drop them, so nobody has to open Steam's window for it.
// It runs inside the game environment and uses the Steam library that comes with the game. engine.sh compiles it there.
//   list             "@item ID STATE" for every subscription (STATE: Steam's EItemState bits, 4 = installed)
//   add ID..         subscribe; Steam then downloads by itself
//   remove ID..      unsubscribe; Steam then deletes the files
// Every answer is one line that starts with "@". While this runs, Steam believes the game is open: about a second.
using System;
using System.Runtime.InteropServices;
using System.Threading;
using Steamworks;

static class Workshop {
    static int Main(string[] args) {
        if (args.Length == 0) return 2;
        if (!SteamAPI.Init()) { Console.WriteLine("@error steam"); return 3; }
        int code = 0;
        try {
            if (args[0] == "list") {
                var ids = new PublishedFileId_t[SteamUGC.GetNumSubscribedItems()];
                SteamUGC.GetSubscribedItems(ids, (uint)ids.Length);
                foreach (var id in ids) Console.WriteLine("@item " + id + " " + SteamUGC.GetItemState(id));
            } else {
                for (int i = 1; i < args.Length; i++) {
                    var id = new PublishedFileId_t(ulong.Parse(args[i]));
                    EResult result = args[0] == "add"
                        ? Wait<RemoteStorageSubscribePublishedFileResult_t>(SteamUGC.SubscribeItem(id), RemoteStorageSubscribePublishedFileResult_t.k_iCallback, r => r.m_eResult)
                        : Wait<RemoteStorageUnsubscribePublishedFileResult_t>(SteamUGC.UnsubscribeItem(id), RemoteStorageUnsubscribePublishedFileResult_t.k_iCallback, r => r.m_eResult);
                    if (args[0] == "add" && result == EResult.k_EResultOK) SteamUGC.DownloadItem(id, true);
                    if (result != EResult.k_EResultOK) code = 4;
                    Console.WriteLine((result == EResult.k_EResultOK ? "@ok " : "@failed ") + id + " " + (int)result);
                }
            }
        } finally { Console.Out.Flush(); SteamAPI.Shutdown(); }
        return code;
    }

    // Asks for the answer instead of having it delivered: SteamAPI.RunCallbacks also wakes Steam's network code, which
    // trips over Wine, writes a crash report and holds this program for 12 seconds.
    static EResult Wait<T>(SteamAPICall_t call, int number, Func<T, EResult> read) {
        int size = Marshal.SizeOf(typeof(T)); IntPtr data = Marshal.AllocHGlobal(size); bool broken;
        for (int i = 0; i < 1000; i++) {
            if (SteamUtils.IsAPICallCompleted(call, out broken))
                return !broken && SteamUtils.GetAPICallResult(call, data, size, number, out broken) && !broken
                    ? read((T)Marshal.PtrToStructure(data, typeof(T))) : EResult.k_EResultIOFailure;
            Thread.Sleep(20);
        }
        return EResult.k_EResultTimeout;
    }
}
