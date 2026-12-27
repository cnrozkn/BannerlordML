// late.exe: an answer that comes too late. Starts reading from a pipe, gives the memory for the result back, and lets the answer come
// in while the thread is busy. Windows drops such a result. Wine used to end the program, which is how Steam's first update got lost.
typedef unsigned int U; typedef void *P; typedef unsigned long long Q;
#define API __declspec(dllimport)
API P CreateNamedPipeA(const char *, U, U, U, U, U, U, P); API P CreateFileA(const char *, U, U, P, U, U, P); API int ReadFile(P, P, U, U *, P); API int WriteFile(P, const void *, U, U *, P);
API P VirtualAlloc(P, Q, U, U); API int VirtualFree(P, Q, U); API P CreateThread(P, Q, P, P, U, U *); API void Sleep(U); API P GetStdHandle(U); API void ExitProcess(U); API U GetLastError(void);
static char letter; static P client;
static void say(const char *s) { U n = 0, w; while (s[n]) n++; WriteFile(GetStdHandle((U)-11), s, n, &w, 0); }
static U answer(P x) { U n; Sleep(200); WriteFile(client, "x", 1, &n, 0); return 0; }
void start(void) {
  for (int i = 0; i < 5; i++) {
    P server = CreateNamedPipeA("\\\\.\\pipe\\late", 0x40000003, 0, 5, 64, 64, 0, 0); client = CreateFileA("\\\\.\\pipe\\late", 0xC0000000, 0, 0, 3, 0, 0);
    P result = VirtualAlloc(0, 4096, 0x3000, 4); U n; if (server == (P)-1 || client == (P)-1 || !result) { say("no pipe\r\n"); ExitProcess(1); }
    if (ReadFile(server, &letter, 1, &n, result) || GetLastError() != 997) { say("not pending\r\n"); ExitProcess(1); }
    VirtualFree(result, 0, 0x8000); CreateThread(0, 0, (P)answer, 0, 0, 0);
    volatile U *clock = (volatile U *)0x7FFE0008; U begun = *clock; while (*clock - begun < 6000000) {}      // 0.6 s, without a call Wine could use
  }
  say("Late answers do no harm\r\n"); ExitProcess(0);
}
