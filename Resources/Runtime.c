// BannerlordML.exe: loads the .NET runtime that ships with the game and hands over to BannerlordML.Start.exe (Runtime.cs).
//   BannerlordML.exe PROGRAM [ARG..]
// The game brings .NET 6 for its Xbox edition. Under Wine its Steam edition would run on Wine Mono instead, which takes longer
// to load and needs more memory: docs/engine.md has the numbers. scripts/make-runtime.sh compiles this with Xcode's clang, no C library.
// Exit code 90 means that the runtime did not start; engine.sh then uses Wine Mono.
typedef unsigned short W; typedef unsigned int U; typedef void *P;
#define API __declspec(dllimport)
API P LoadLibraryExW(const W *, P, U); API P GetProcAddress(P, const char *); API U GetModuleFileNameW(P, W *, U); API W *GetCommandLineW(void);
API P FindFirstFileW(const W *, P); API int FindNextFileW(P, P); API int WideCharToMultiByte(U, U, const W *, int, char *, int, const char *, int *);
API void ExitProcess(U); API P GetStdHandle(U); API int WriteFile(P, const void *, U, U *, P); API U GetLastError(void);
API W **CommandLineToArgvW(const W *, int *);

typedef struct { U attributes, times[6], sizeHigh, sizeLow, reserved[2]; W name[260], shortName[14]; } Found;
typedef int (*Initialize)(const char *exe, const char *domain, int count, const char **keys, const char **values, P *host, U *id);
typedef int (*Execute)(P host, U id, int argc, const char **argv, const char *assembly, U *exitCode);
enum { LIST = 600000, NAMES = 1024, ARGS = 250 };
static W dir[1024], file[2048], pattern[2048];
static char list[LIST], base[4096], native[16384], start_[8192], text[65536], name[2048], folder[4096], seen[NAMES][96];
static const char *args[ARGS]; static int known; static Found found;

static int length(const char *s) { int n = 0; while (s[n]) n++; return n; }
static int add(char *to, int at, const char *s) { while (*s) to[at++] = *s++; to[at] = 0; return at; }
static void join(W *to, const W *a, const W *b) { while (*a) *to++ = *a++; while (*b) *to++ = *b++; *to = 0; }
static int utf8(const W *s, char *to, int size) { return WideCharToMultiByte(65001, 0, s, -1, to, size, 0, 0); }
static char lower(char c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }
static void say(const char *s) { U n; WriteFile(GetStdHandle((U)-12), s, length(s), &n, 0); }
static void fail(const char *what, U code) {
  char hex[10]; for (int i = 0; i < 8; i++) { U v = (code >> (28 - 4 * i)) & 15; hex[i] = v < 10 ? '0' + v : 'a' + v - 10; } hex[8] = '\n'; hex[9] = 0;
  say("@no-runtime "); say(what); say(" "); say(hex); ExitProcess(90);
}
// Two folders hold files of the same name; the first one wins.
static int isKnown(const char *n) {
  for (int i = 0; i < known; i++) { int k = 0; while (seen[i][k] && lower(seen[i][k]) == lower(n[k])) k++; if (!seen[i][k] && !n[k]) return 1; }
  if (known < NAMES && length(n) < 96) add(seen[known++], 0, n);
  return 0;
}
static int addLibraries(int at, const W *sub) {
  join(file, dir, sub); join(pattern, file, L"*.dll"); utf8(file, folder, sizeof folder);
  P search = FindFirstFileW(pattern, &found); if (search == (P)-1) return at;
  do {
    utf8(found.name, name, sizeof name); if (isKnown(name) || at > LIST - 8000) continue;
    if (at) at = add(list, at, ";"); at = add(list, at, folder); at = add(list, at, name);
  } while (FindNextFileW(search, &found));
  return at;
}

void start(void) {
  int n = GetModuleFileNameW(0, dir, 1000), argc, count = 0, used = 0; while (n && dir[n - 1] != '\\') n--; dir[n] = 0; utf8(dir, base, sizeof base);
  W **argv = CommandLineToArgvW(GetCommandLineW(), &argc); if (argc < 2) fail("arguments", 0);
  for (int i = 1; i < argc && count < ARGS; i++) { args[count++] = text + used; used += utf8(argv[i], text + used, sizeof text - used); }
  addLibraries(addLibraries(0, L"Microsoft.WindowsDesktop.App\\"), L"Microsoft.NETCore.App\\");
  int k = add(native, 0, base); k = add(native, k, ";"); k = add(native, k, base); k = add(native, k, "Microsoft.NETCore.App\\;"); k = add(native, k, base); add(native, k, "Microsoft.WindowsDesktop.App\\");
  add(start_, add(start_, 0, base), "BannerlordML.Start.exe");
  join(file, dir, L"Microsoft.NETCore.App\\coreclr.dll"); P clr = LoadLibraryExW(file, 0, 8); if (!clr) fail("coreclr.dll", GetLastError());
  Initialize initialize = (Initialize)GetProcAddress(clr, "coreclr_initialize"); Execute execute = (Execute)GetProcAddress(clr, "coreclr_execute_assembly"); if (!initialize || !execute) fail("exports", 0);
  const char *keys[] = {"TRUSTED_PLATFORM_ASSEMBLIES", "APP_PATHS", "NATIVE_DLL_SEARCH_DIRECTORIES", "APP_CONTEXT_BASE_DIRECTORY"}, *values[] = {list, base, native, base};
  P host; U id, code = 0; int result = initialize(start_, "Bannerlord", 4, keys, values, &host, &id); if (result < 0) fail("initialize", result);
  result = execute(host, id, count, args, start_, &code); if (result < 0) fail("start", result);
  ExitProcess(code);
}
