#ifndef OWN_RESPONSIBILITY_H
#define OWN_RESPONSIBILITY_H

#include <spawn.h>
#include <sys/types.h>

/// macOS counts what a program does as done by the app that started it, with all permissions of that app. A program started with these
/// attributes answers for itself instead, so a shell or an editor's extension can't use Underlay's Full Disk Access.
/// Returns 0, or an error number.
int own_responsibility(posix_spawnattr_t *attributes);

/// The process whose permissions count for this one, or -1 if macOS doesn't say.
pid_t responsible_process(pid_t process);

#endif
