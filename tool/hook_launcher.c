// The signed runtime loads the signed Mach-O AOT library in the same bundle.
// Resolve relative to the executable, never the caller's working directory.
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    char path[PATH_MAX], resolved[PATH_MAX], runtime[PATH_MAX], library[PATH_MAX];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) || !realpath(path, resolved)) return 1;
    char *slash = strrchr(resolved, '/');
    if (!slash) return 1;
    *slash = 0;
    int n = snprintf(runtime, sizeof runtime, "%s/turncast-runtime", resolved);
    if (n < 0 || n >= (int)sizeof runtime) return 1;
    n = snprintf(library, sizeof library, "%s/../Frameworks/TurncastHook.dylib", resolved);
    if (n < 0 || n >= (int)sizeof library) return 1;
    char **args = calloc((size_t)argc + 2, sizeof *args);
    if (!args) return 1;
    args[0] = runtime;
    args[1] = library;
    for (int i = 1; i < argc; ++i) args[i+1] = argv[i];
    execv(runtime, args);
    perror("Could not start Turncast");
    return 1;
}
