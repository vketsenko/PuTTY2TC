/* Minimal stand-in for Total Commander: loads the SFTP plugin (WFX) and drives it. */
#include <windows.h>
#include <stdio.h>
#include <string.h>
typedef struct { int size; DWORD lo, hi; char DefaultIniName[MAX_PATH]; } FsDefaultParamStruct;
typedef struct { DWORD SizeLow, SizeHigh; FILETIME LastWriteTime; int Attr; } RemoteInfoStruct;
static int __stdcall Prog(int n, char *s, char *t, int p) { (void)n; (void)s; (void)t; (void)p; return 0; }
static int __stdcall ProgW(int n, WCHAR *s, WCHAR *t, int p) { (void)n; (void)s; (void)t; (void)p; return 0; }
static void __stdcall Log(int n, int ty, char *s) { (void)n; printf("  [log %d] %s\n", ty, s); fflush(stdout); }
static void __stdcall LogW(int n, int ty, WCHAR *s) { (void)n; printf("  [log %d] %ls\n", ty, s); fflush(stdout); }
static BOOL __stdcall Req(int n, int ty, char *title, char *text, char *ret, int max) { (void)n; (void)ret; (void)max;
    printf("  [request type %d] %s | %s\n", ty, title ? title : "", text ? text : ""); fflush(stdout); return ty == 9 || ty == 8 || ty == 10; }
static BOOL __stdcall ReqW(int n, int ty, WCHAR *title, WCHAR *text, WCHAR *ret, int max) { (void)n; (void)ret; (void)max;
    printf("  [request type %d] %ls | %ls\n", ty, title ? title : L"", text ? text : L""); fflush(stdout); return ty == 9 || ty == 8 || ty == 10; }
#define GET(name) FARPROC name = GetProcAddress(m, #name); if(!name) { printf("missing export %s\n", #name); return 2; }
int main(int argc, char **argv)
{   /* argv: plugin.wfx64 inidir connection remotedir localfile localcopy */
    HMODULE m; FsDefaultParamStruct dps; WIN32_FIND_DATAA fd; HANDLE h; char p[1024]; int n = 0, rc; RemoteInfoStruct ri;
    if(argc < 7) return 1;
    m = LoadLibraryA(argv[1]); if(!m) { printf("LoadLibrary failed %lu\n", GetLastError()); return 2; }
    { GET(FsInit) GET(FsInitW) GET(FsSetDefaultParams) GET(FsFindFirst) GET(FsFindNext) GET(FsFindClose) GET(FsPutFile) GET(FsGetFile) GET(FsDeleteFile) GET(FsDisconnect)
    ((int (__stdcall *)(int, void *, void *, void *))FsInit)(1, Prog, Log, Req);
    ((int (__stdcall *)(int, void *, void *, void *))FsInitW)(1, ProgW, LogW, ReqW);
    memset(&dps, 0, sizeof(dps)); dps.size = sizeof(dps); dps.lo = 10; dps.hi = 2; snprintf(dps.DefaultIniName, MAX_PATH, "%s\\fsplugin.ini", argv[2]);
    ((void (__stdcall *)(FsDefaultParamStruct *))FsSetDefaultParams)(&dps);
    snprintf(p, sizeof(p), "\\%s\\%s", argv[3], argv[4]);
    printf("FindFirst %s\n", p); fflush(stdout);
    h = ((HANDLE (__stdcall *)(char *, WIN32_FIND_DATAA *))FsFindFirst)(p, &fd);
    if(h == INVALID_HANDLE_VALUE) { printf("RESULT: CONNECT/LIST FAILED (error %lu)\n", GetLastError()); return 3; }
    do { n++; } while(((BOOL (__stdcall *)(HANDLE, WIN32_FIND_DATAA *))FsFindNext)(h, &fd));
    ((int (__stdcall *)(HANDLE))FsFindClose)(h);
    printf("listed %d entries\n", n);
    snprintf(p, sizeof(p), "\\%s\\%s\\wfxtest.bin", argv[3], argv[4]);
    rc = ((int (__stdcall *)(char *, char *, int))FsPutFile)(argv[5], p, 1); printf("PutFile rc=%d\n", rc);
    memset(&ri, 0, sizeof(ri));
    rc = ((int (__stdcall *)(char *, char *, int, RemoteInfoStruct *))FsGetFile)(p, argv[6], 1, &ri); printf("GetFile rc=%d\n", rc);
    rc = ((BOOL (__stdcall *)(char *))FsDeleteFile)(p); printf("DeleteFile ok=%d\n", rc);
    snprintf(p, sizeof(p), "\\%s", argv[3]); ((BOOL (__stdcall *)(char *))FsDisconnect)(p);
    printf("RESULT: OK\n"); }
    return 0;
}
