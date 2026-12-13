// Runs selected engine-called methods (such as CanvasScaler's canvas callback) only every Nth frame.
//
// Unity calls these through il2cpp_runtime_invoke, which jumps to MethodInfo::methodPointer. We point that field
// at a thunk that looks the MethodInfo up and calls the original at the requested rate. Direct calls from game
// code are not affected.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

typedef void* (*domain_get_t)(void);
typedef void** (*domain_get_assemblies_t)(void* domain, size_t* size);
typedef void* (*assembly_get_image_t)(void* assembly);
typedef void* (*class_from_name_t)(void* image, const char* ns, const char* name);
typedef const void* (*class_get_method_from_name_t)(void* klass, const char* name, int argsCount);
typedef void (*Method_t)(void* self, const void* mi);

typedef struct Slot
{
    const void* mi;
    void* orig;
    _Atomic int every;
} Slot;

#define MAX_SLOTS 16
static Slot g_slots[MAX_SLOTS];
static _Atomic int g_slotCount;
static _Atomic unsigned g_frame;

static void Thunk(void* self, const void* mi)
{
    int n = atomic_load(&g_slotCount);
    for (int i = 0; i < n; i++)
    {
        Slot* s = &g_slots[i];
        if (s->mi != mi) continue;
        int every = atomic_load(&s->every);
        if (every > 1 && atomic_load(&g_frame) % (unsigned)every != 0) return;
        ((Method_t)s->orig)(self, mi);
        return;
    }
}

// Finds the on-disk path of the loaded GameAssembly.so and opens a handle to it. Unity loads it with
// RTLD_LOCAL, so its exports are not visible through dlsym(RTLD_DEFAULT, ...).
static void* GameAssemblyHandle(void)
{
    static void* handle = NULL;
    if (handle) return handle;

    FILE* f = fopen("/proc/self/maps", "r");
    if (!f) return NULL;

    char line[4096];
    while (fgets(line, sizeof(line), f))
    {
        unsigned long start, end, offset, inode;
        unsigned int devMajor, devMinor;
        char perms[8] = {0};
        int consumed = 0;
        if (sscanf(line, "%lx-%lx %7s %lx %x:%x %lu %n", &start, &end, perms, &offset, &devMajor, &devMinor,
                   &inode, &consumed) != 7)
            continue;

        char* path = line + consumed;
        while (*path == ' ') path++;
        size_t len = strlen(path);
        while (len > 0 && (path[len - 1] == '\n' || path[len - 1] == '\r')) path[--len] = '\0';
        if (!strstr(path, "GameAssembly.so")) continue;

        handle = dlopen(path, RTLD_NOW | RTLD_NOLOAD);
        if (handle) break;
    }
    fclose(f);
    return handle;
}

// True when the address belongs to GameAssembly.so.
static int InGameAssembly(uintptr_t addr)
{
    FILE* f = fopen("/proc/self/maps", "r");
    if (!f) return 0;

    char line[4096];
    int found = 0;
    while (fgets(line, sizeof(line), f))
    {
        if (!strstr(line, "GameAssembly.so")) continue;

        unsigned long start, end;
        if (sscanf(line, "%lx-%lx", &start, &end) != 2) continue;
        if (addr >= (uintptr_t)start && addr < (uintptr_t)end) { found = 1; break; }
    }
    fclose(f);
    return found;
}

// Finds the mapping that contains addr, with its page-aligned start/length and current protection.
static int GetPageInfo(void* addr, void** pageStart, size_t* pageLen, int* prot)
{
    FILE* f = fopen("/proc/self/maps", "r");
    if (!f) return -1;

    char line[4096];
    int found = 0;
    while (fgets(line, sizeof(line), f))
    {
        unsigned long start, end;
        char perms[8] = {0};
        if (sscanf(line, "%lx-%lx %7s", &start, &end, perms) != 3) continue;
        if ((uintptr_t)addr < (uintptr_t)start || (uintptr_t)addr >= (uintptr_t)end) continue;

        long pageSize = sysconf(_SC_PAGESIZE);
        if (pageSize <= 0) pageSize = 4096;
        uintptr_t page = (uintptr_t)start & ~((uintptr_t)pageSize - 1);

        *pageStart = (void*)page;
        *pageLen = (size_t)((uintptr_t)end - page);
        *prot = (perms[0] == 'r' ? PROT_READ : 0) | (perms[1] == 'w' ? PROT_WRITE : 0) | (perms[2] == 'x' ? PROT_EXEC : 0);
        found = 1;
        break;
    }
    fclose(f);
    return found ? 0 : -1;
}

// Hooks the parameterless method ns.cls::method. Returns its slot (>= 0) or an error (< 0).
int RaotPerf_ThrottleUpdate(const char* ns, const char* cls, const char* method)
{
    void* gameAssembly = GameAssemblyHandle();
    if (!gameAssembly) return -1;

    domain_get_t domain_get = (domain_get_t)dlsym(gameAssembly, "il2cpp_domain_get");
    domain_get_assemblies_t get_assemblies = (domain_get_assemblies_t)dlsym(gameAssembly, "il2cpp_domain_get_assemblies");
    assembly_get_image_t get_image = (assembly_get_image_t)dlsym(gameAssembly, "il2cpp_assembly_get_image");
    class_from_name_t from_name = (class_from_name_t)dlsym(gameAssembly, "il2cpp_class_from_name");
    class_get_method_from_name_t get_method = (class_get_method_from_name_t)dlsym(gameAssembly, "il2cpp_class_get_method_from_name");
    if (!domain_get || !get_assemblies || !get_image || !from_name || !get_method) return -2;

    const void* mi = NULL;
    size_t count = 0;
    void** assemblies = get_assemblies(domain_get(), &count);
    for (size_t i = 0; i < count && !mi; i++)
    {
        void* klass = from_name(get_image(assemblies[i]), ns, cls);
        if (klass) mi = get_method(klass, method, 0);
    }
    if (!mi) return -3;

    int used = atomic_load(&g_slotCount);
    for (int i = 0; i < used; i++)
        if (g_slots[i].mi == mi) return i;

    // Sanity check of the MethodInfo layout: [0] methodPointer (inside GameAssembly).
    void** fields = (void**)mi;
    if (!fields[0] || !InGameAssembly((uintptr_t)fields[0])) return -4;

    int slot = used;
    if (slot >= MAX_SLOTS) return -5;

    g_slots[slot].mi = mi;
    g_slots[slot].orig = fields[0];
    atomic_store(&g_slots[slot].every, 0);
    atomic_store(&g_slotCount, slot + 1); // publish the slot before redirecting the call

    void* pageStart = NULL;
    size_t pageLen = 0;
    int oldProt = 0;
    if (GetPageInfo(fields, &pageStart, &pageLen, &oldProt) != 0) return -6;
    if (mprotect(pageStart, pageLen, PROT_READ | PROT_WRITE) != 0) return -6;
    fields[0] = (void*)&Thunk;
    mprotect(pageStart, pageLen, oldProt);
    return slot;
}

// every: 0 or 1 = every frame, N = every Nth frame.
void RaotPerf_SetThrottle(int slot, int every)
{
    if (slot >= 0 && slot < atomic_load(&g_slotCount)) atomic_store(&g_slots[slot].every, every);
}

// Called by the mod once per frame.
void RaotPerf_FrameTick(void)
{
    atomic_fetch_add(&g_frame, 1);
}
