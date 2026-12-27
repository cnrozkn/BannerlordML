// draw.exe: opens a window, fills it through Direct3D 11 for a while, and reads one pixel back. Exit code 0: the colour is right.
// The same way the game draws: DXMT, Metal, and the view Wine makes for it. Compiled like Resources/Runtime.c, without a C library.
typedef unsigned int U; typedef void *P; typedef long long L; typedef unsigned char B;
#define API __declspec(dllimport)
API P CreateWindowExA(U, const char *, const char *, U, int, int, int, int, P, P, P, P); API int PeekMessageA(P, P, U, U, U); API L DispatchMessageA(P);
API P GetStdHandle(U); API int WriteFile(P, const void *, U, U *, P); API void ExitProcess(U); API void Sleep(U);
API int D3D11CreateDeviceAndSwapChain(P, int, P, U, const U *, U, U, const void *, P *, P *, U *, P *);
int _fltused;
static void say(const char *s) { U n = 0, w; while (s[n]) n++; WriteFile(GetStdHandle((U)-11), s, n, &w, 0); }
static void hex(const char *what, U v) { char b[12]; for (int i = 0; i < 8; i++) { U d = (v >> (28 - 4 * i)) & 15; b[i] = d < 10 ? '0' + d : 'a' + d - 10; } b[8] = '\r'; b[9] = '\n'; b[10] = 0; say(what); say(" "); say(b); }
#define CALL(o, n, ...) (((int (*)(P, ...))(*(P **)(o))[n])(o, ##__VA_ARGS__))
static void need(const char *what, int r) { hex(what, r); if (r < 0) ExitProcess(2); }
typedef struct { U w, h, hz, per, format, order, scaling, samples, quality, usage, count, pad; P window; U windowed, effect, flags, pad2; } Chain;
typedef struct { U w, h, mips, slices, format, samples, quality, usage, bind, cpu, misc; } Texture;
typedef struct { B *data; U row, depth; } Mapped;
static const B texture2d[16] = {0xf2, 0xaa, 0x15, 0x6f, 0x08, 0xd2, 0x89, 0x4e, 0x9a, 0xb4, 0x48, 0x95, 0x35, 0xd3, 0x4f, 0x9c};
static Chain c; static Texture t; static Mapped m; static L message[8]; static float colour[4];
void start(void) {
  P window = CreateWindowExA(0, "STATIC", "BannerlordML draws", 0x10CF0000, 80, 80, 800, 600, 0, 0, 0, 0); if (!window) { say("no window\r\n"); ExitProcess(1); }
  P chain, device, context, back, view, copy; U level = 0;
  c.w = 800; c.h = 600; c.hz = 60; c.per = 1; c.format = 28; c.samples = 1; c.usage = 0x20; c.count = 2; c.window = window; c.windowed = 1;
  need("device", D3D11CreateDeviceAndSwapChain(0, 1, 0, 0, 0, 0, 7, &c, &chain, &device, &level, &context)); hex("feature level", level);
  need("buffer", CALL(chain, 9, 0, texture2d, &back)); need("view", CALL(device, 9, back, (P)0, &view));
  colour[0] = 0.2f; colour[1] = 0.6f; colour[2] = 0.4f; colour[3] = 1;
  t.w = 800; t.h = 600; t.mips = t.slices = t.samples = 1; t.format = 28; t.usage = 3; t.cpu = 0x20000;
  need("copy", CALL(device, 5, &t, (P)0, &copy));
  for (int i = 0; i < 300; i++) {
    while (PeekMessageA(message, 0, 0, 0, 1)) DispatchMessageA(message);
    CALL(context, 50, view, colour); if (i == 100) CALL(context, 47, copy, back);
    int r = CALL(chain, 8, 0, 0); if (r < 0) need("present", r); Sleep(16);
  }
  need("read", CALL(context, 14, copy, 0, 1, 0, &m)); B *p = m.data + 300 * (U)m.row + 400 * 4; U pixel = p[0] << 16 | p[1] << 8 | p[2]; hex("pixel", pixel);
  ExitProcess(pixel == 0x339966 ? 0 : 3);
}
