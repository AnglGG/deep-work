/*
 * deepwork-power-watcher: dead-man switch for SleepDisabled (lid-closed mode).
 *
 * launchd starts it only when a client connects to its socket (socket activation).
 * A client that sends "lock" holds SleepDisabled=1 for as long as its connection
 * stays open AND its process lives. The watcher learns of the holder's end from the
 * connection closing (EOF) or from kqueue EVFILT_PROC/NOTE_EXIT on the peer pid,
 * whichever comes first (NOTE_EXIT also covers a socket leaked into a child).
 * With no holders left it restores SleepDisabled=0 and exits: when nobody holds
 * the lock it is not in memory. No timers, no polling, no heartbeat: it blocks in
 * kevent() with an infinite timeout.
 *
 * The only privileged action is `pmset -a disablesleep 0|1`, through
 * `sudo -n` (user agent + exact sudoers rule) or directly when run as root.
 *
 * Protocol (one line per command): "lock\n" | "recover\n" -> reply "ok\n" | "err\n".
 * "recover" asks to force SleepDisabled=0 if nobody holds the lock.
 * Test hooks: --listen-fd N (socket created by a harness instead of launchd),
 * DEEPWORK_POWER_PMSET=<path> replaces /usr/bin/pmset (only when not root).
 * Every exit is status 0; launchd (KeepAlive.SuccessfulExit=false) restarts it only after a crash or SIGKILL.
 */
#include <errno.h>
#include <fcntl.h>
#include <dlfcn.h>
#include <launch.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#define MAX_CLIENTS 16
extern char **environ;

struct client { int fd; pid_t pid; int holds; size_t used; char line[32]; };
static struct client clients[MAX_CLIENTS];
static int applied = -1; /* -1 unknown, else last value written */
static int kq = -1;

static int apply(int value) {
    if (applied == value) return 0;
    const char *pmset = "/usr/bin/pmset";
    const char *override = getenv("DEEPWORK_POWER_PMSET");
    if (override && *override && geteuid() != 0) pmset = override;
    const char *arg = value ? "1" : "0";
    char *root_argv[] = {(char *)pmset, "-a", "disablesleep", (char *)arg, NULL};
    char *sudo_argv[] = {"/usr/bin/sudo", "-n", (char *)pmset, "-a", "disablesleep", (char *)arg, NULL};
    char **argv = (geteuid() == 0 || override) ? root_argv : sudo_argv;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_setflags(&attr, POSIX_SPAWN_CLOEXEC_DEFAULT);
    posix_spawn_file_actions_addinherit_np(&actions, 1);
    posix_spawn_file_actions_addinherit_np(&actions, 2);
    pid_t pid; int status = 0;
    int rc = posix_spawn(&pid, argv[0], &actions, &attr, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attr);
    if (rc != 0) return -1;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) return -1;
    applied = value;
    return 0;
}

static int holders(void) {
    int n = 0;
    for (int i = 0; i < MAX_CLIENTS; i++) if (clients[i].fd >= 0 && clients[i].holds) n++;
    return n;
}

static int connected(void) {
    int n = 0;
    for (int i = 0; i < MAX_CLIENTS; i++) if (clients[i].fd >= 0) n++;
    return n;
}

static void drop(int i) {
    if (clients[i].fd < 0) return;
    close(clients[i].fd); /* closing removes its kevents */
    if (clients[i].pid > 0) {
        struct kevent ev;
        EV_SET(&ev, clients[i].pid, EVFILT_PROC, EV_DELETE, 0, 0, NULL);
        kevent(kq, &ev, 1, NULL, 0, NULL);
    }
    clients[i].fd = -1; clients[i].pid = 0; clients[i].holds = 0; clients[i].used = 0;
}

static void reply(int fd, int ok) { (void)!write(fd, ok ? "ok\n" : "err\n", ok ? 3 : 4); }

static void accept_one(int listener) {
    int fd = accept(listener, NULL, NULL);
    if (fd < 0) return;
    int slot = -1;
    for (int i = 0; i < MAX_CLIENTS; i++) if (clients[i].fd < 0) { slot = i; break; }
    if (slot < 0) { close(fd); return; }
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    int nosig = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosig, sizeof nosig);
    pid_t pid = 0; socklen_t len = sizeof pid;
    if (getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) != 0) pid = 0;
    clients[slot].fd = fd; clients[slot].pid = pid; clients[slot].holds = 0; clients[slot].used = 0;
    struct kevent ev[2]; int n = 0;
    EV_SET(&ev[n++], fd, EVFILT_READ, EV_ADD, 0, 0, (void *)(intptr_t)slot);
#ifndef WATCH_EOF_ONLY
    if (pid > 0) EV_SET(&ev[n++], pid, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT, 0, (void *)(intptr_t)slot);
#endif
    struct kevent out[2];
    int r = kevent(kq, ev, n, out, n, &(struct timespec){0, 0});
    for (int i = 0; i < r; i++)
        if ((out[i].flags & EV_ERROR) && out[i].filter == EVFILT_PROC) { clients[slot].pid = 0; drop(slot); }
}

static void read_one(int i) {
    char buffer[64];
    ssize_t n = read(clients[i].fd, buffer, sizeof buffer);
#ifndef WATCH_EXIT_ONLY
    if (n == 0 || (n < 0 && errno != EINTR && errno != EAGAIN)) { drop(i); return; }
#else
    if (n == 0) { struct kevent ev; EV_SET(&ev, clients[i].fd, EVFILT_READ, EV_DELETE, 0, 0, NULL); kevent(kq, &ev, 1, NULL, 0, NULL); return; }
    if (n < 0) return;
#endif
    for (ssize_t k = 0; k < n; k++) {
        if (buffer[k] != '\n') {
            if (clients[i].used + 1 >= sizeof clients[i].line) { drop(i); return; }
            clients[i].line[clients[i].used++] = buffer[k];
            continue;
        }
        clients[i].line[clients[i].used] = 0; clients[i].used = 0;
        if (strcmp(clients[i].line, "lock") == 0) {
            clients[i].holds = 1;
            reply(clients[i].fd, apply(1) == 0);
        } else if (strcmp(clients[i].line, "recover") == 0) {
            reply(clients[i].fd, holders() > 0 || apply(0) == 0);
        } else { drop(i); return; }
    }
}

/* Reads SleepDisabled only on the login path, through dlopen, so the lock path never maps
 * CoreFoundation/IOKit (smaller footprint while a lock is held). 1 set, 0 clear, -1 unknown. */
static int sleep_disabled_now(void) {
    void *cf = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY);
    void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
    if (!cf || !io) return -1;
    const void *(*copy)(void) = (const void *(*)(void))dlsym(io, "IOPMCopySystemPowerSettings");
    const void *(*create)(const void *, const char *, unsigned) = (const void *(*)(const void *, const char *, unsigned))dlsym(cf, "CFStringCreateWithCString");
    const void *(*get)(const void *, const void *) = (const void *(*)(const void *, const void *))dlsym(cf, "CFDictionaryGetValue");
    unsigned char (*truthy)(const void *) = (unsigned char (*)(const void *))dlsym(cf, "CFBooleanGetValue");
    unsigned long (*type_of)(const void *) = (unsigned long (*)(const void *))dlsym(cf, "CFGetTypeID");
    unsigned long (*bool_type)(void) = (unsigned long (*)(void))dlsym(cf, "CFBooleanGetTypeID");
    unsigned char (*number)(const void *, long, void *) = (unsigned char (*)(const void *, long, void *))dlsym(cf, "CFNumberGetValue");
    void (*release)(const void *) = (void (*)(const void *))dlsym(cf, "CFRelease");
    if (!copy || !create || !get || !truthy || !type_of || !bool_type || !number || !release) return -1;
    const void *settings = copy();
    if (!settings) return -1;
    const void *key = create(NULL, "SleepDisabled", 0x08000100 /* kCFStringEncodingUTF8 */);
    const void *value = get(settings, key);
    int result = 0;
    if (value) {
        if (type_of(value) == bool_type()) result = truthy(value) ? 1 : 0;
        else { int n = 1; number(value, 9 /* kCFNumberIntType */, &n); result = n != 0; }
    }
    release(key); release(settings);
    return result;
}

static void finish(int code) {
    if (holders() == 0) apply(0);
    _exit(code);
}

/* SIGTERM/SIGINT/SIGHUP (logout, launchctl bootout): the watcher is going away, so nobody would be left
 * to restore the flag. Always 0; a holder that is still alive reconnects and launchd starts a new watcher. */
static void stop_now(void) {
    applied = -1;
    apply(0);
    _exit(0);
}

int main(int argc, char **argv) {
    int listener = -1;
    if (argc == 3 && strcmp(argv[1], "--listen-fd") == 0) listener = atoi(argv[2]);
    else {
        int *fds = NULL; size_t count = 0;
        if (launch_activate_socket("Listener", &fds, &count) != 0 || count < 1) return 0; /* exit 0: never a respawn loop */
        listener = fds[0];
        free(fds);
    }
    for (int i = 0; i < MAX_CLIENTS; i++) clients[i].fd = -1;
    signal(SIGPIPE, SIG_IGN);
    signal(SIGTERM, SIG_IGN); signal(SIGINT, SIG_IGN); signal(SIGHUP, SIG_IGN);
    kq = kqueue();
    if (kq < 0) return 0;
    fcntl(listener, F_SETFL, fcntl(listener, F_GETFL) | O_NONBLOCK);
    struct kevent ev[4];
    EV_SET(&ev[0], listener, EVFILT_READ, EV_ADD, 0, 0, (void *)(intptr_t)-1);
    EV_SET(&ev[1], SIGTERM, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    EV_SET(&ev[2], SIGINT, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    EV_SET(&ev[3], SIGHUP, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    if (kevent(kq, ev, 4, NULL, 0, NULL) != 0) return 0;
    /* RunAtLoad (login): started with no pending connection means nobody can hold the lock yet,
     * so a SleepDisabled=1 left by a crash or reboot is restored to 0, and the watcher exits. */
    struct kevent pending = {0};
    int first = kevent(kq, NULL, 0, &pending, 1, &(struct timespec){0, 0});
    if (first < 0) pending.filter = 0;
    if (first == 0) {
        if (sleep_disabled_now() != 0) apply(0);
        return 0;
    }
    int served = 0;
    for (;;) {
        struct kevent got[8];
        int n;
        if (pending.filter) { got[0] = pending; pending.filter = 0; n = 1; }
        else n = kevent(kq, NULL, 0, got, 8, NULL); /* blocks forever: no timeout */
        if (n < 0) { if (errno == EINTR) continue; finish(0); }
        for (int k = 0; k < n; k++) {
            intptr_t slot = (intptr_t)got[k].udata;
            if (got[k].filter == EVFILT_SIGNAL) stop_now();
            else if (got[k].filter == EVFILT_PROC) { if (slot >= 0 && clients[slot].pid == (pid_t)got[k].ident) { clients[slot].pid = 0; drop((int)slot); } }
            else if (slot < 0) { accept_one(listener); served = 1; }
            else if (clients[slot].fd == (int)got[k].ident) read_one((int)slot);
        }
        if (holders() == 0 && applied == 1) apply(0);
        if (served && connected() == 0) finish(0);
    }
}
