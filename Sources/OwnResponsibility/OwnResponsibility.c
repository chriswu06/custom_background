#include "OwnResponsibility.h"
#include <dlfcn.h>
#include <errno.h>

// Not in Apple's headers. Browsers and editors use it for the same purpose.
typedef int (*disclaim_function)(posix_spawnattr_t *, int);

static disclaim_function disclaim;
static posix_spawnattr_t in_place;
static int is_ready;

// Before anything else runs, as there must be no such work between a fork and the new program.
__attribute__((constructor)) static void prepare(void) {
    disclaim = (disclaim_function)dlsym(RTLD_DEFAULT, "responsibility_spawnattrs_setdisclaim");
    is_ready = posix_spawnattr_init(&in_place) == 0 && posix_spawnattr_setflags(&in_place, POSIX_SPAWN_SETEXEC) == 0
        && own_responsibility(&in_place) == 0;
}

int own_responsibility(posix_spawnattr_t *attributes) { return disclaim ? disclaim(attributes, 1) : ENOTSUP; }

pid_t responsible_process(pid_t process) {
    pid_t (*ask)(pid_t) = (pid_t (*)(pid_t))dlsym(RTLD_DEFAULT, "responsibility_get_pid_responsible_for_pid");
    return ask ? ask(process) : -1;
}

// SwiftTerm starts the terminal's program with execve, which keeps Underlay responsible, and has no setting for that. Being part of
// the same executable, its call arrives here instead of in the system. scripts/build-app.sh checks that it still does.
int execve(const char *path, char *const arguments[], char *const environment[]) {
    int error = is_ready ? posix_spawn(0, path, 0, &in_place, arguments, environment) : ENOTSUP;
    // Only after a failure is there anything left to return to.
    errno = error;
    return -1;
}
