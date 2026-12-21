/*
 * deepwork-power-watcher: dead-man switch for SleepDisabled (lid-closed mode).
 *
 * launchd starts it only when a client connects to its socket (socket activation).
 * A client that sends "lock" holds SleepDisabled=1 for as long as its connection
 * stays open AND its process lives. The watcher learns of the holder's end from the
 * connection closing (EOF) or from kqueue EVFILT_PROC/NOTE_EXIT on the peer pid,
 * whichever comes first (NOTE_EXIT also covers a socket leaked into a child).
 * With no holders left it restores SleepDisabled=0 and exits: when nobody holds
 * the lock it is not in memory. Without a lock it never wakes: it blocks in kevent() with an
 * infinite timeout (a short handshake timeout only while a client has not sent a command yet).
 *
 * Guard while the lock is held: something else can write SleepDisabled=0 behind our back (another
 * keep-awake app, a settings reset; see Amphetamine-Enhancer #42 and #46, where a 34 h session lost the lid
 * this way). macOS posts no notification for that flag, so the watcher re-reads it on every power-source
 * change (notify fd, no polling) and on one background-coalesced kqueue timer (GUARD_SECONDS, NOTE_BACKGROUND),
 * and writes 1 again if it finds 0. The timer exists only while a lock is held.
 *
 * The only privileged action is `pmset -a disablesleep 0|1`, through
 * `sudo -n` (user agent + exact sudoers rule) or directly when run as root.
 *
 * Protocol (one line per command): "lock\n" | "recover\n" -> reply "ok\n" | "err\n".
 * "recover" asks to force SleepDisabled=0 if nobody holds the lock.
 * Exit status: 1 only when restoring 0 after a holder failed while the flag is known set, so launchd
 * (KeepAlive.SuccessfulExit=false) runs it again; that run has no client, makes three spaced attempts
 * and exits 0, so a permanent failure never loops.
 * Test hooks exist only when built with -DDEEPWORK_POWER_TEST:
 * --listen-fd N (socket created by a harness instead of launchd) and
 * DEEPWORK_POWER_PMSET=<path> (replaces /usr/bin/pmset, never via sudo),
 * DEEPWORK_POWER_FLAG=<path> (a file with 0/1 read instead of the real SleepDisabled) and
 * DEEPWORK_POWER_GUARD=<seconds> (the guard's period).
 */
#include <dlfcn.h>
#include <notify.h>
#include <errno.h>
#include <fcntl.h>
#include <launch.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <poll.h>
#include <time.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#define MAX_CLIENTS 16
#define HANDSHAKE_SECONDS 3
#define GUARD_SECONDS 60
#define GUARD_TIMER 1
#define POWER_UDATA (-2)
extern char **environ;

struct client { int fd; pid_t pid; int holds; uintptr_t id; size_t used; char line[16]; };
static uintptr_t next_id = 1; /* udata of a connection: never 0 (pid events) nor -1 (listener) */
static struct client clients[MAX_CLIENTS];
static int applied = -1; /* -1 unknown, else last value written successfully */
static int kq = -1, listener = -1;
static int guarding = 0, power_fd = -1, power_token = -1;

static int apply(int value) {
    if (applied == value) return 0;
    const char *pmset = "/usr/bin/pmset";
    int direct = geteuid() == 0;
#ifdef DEEPWORK_POWER_TEST
    const char *override = getenv("DEEPWORK_POWER_PMSET");
    if (override && *override && geteuid() != 0) { pmset = override; direct = 1; }
#endif
    const char *arg = value ? "1" : "0";
    char *root_argv[] = {(char *)pmset, "-a", "disablesleep", (char *)arg, NULL};
    char *sudo_argv[] = {"/usr/bin/sudo", "-n", (char *)pmset, "-a", "disablesleep", (char *)arg, NULL};
    char **argv = direct ? root_argv : sudo_argv;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_addinherit_np(&actions, 1);
    posix_spawn_file_actions_addinherit_np(&actions, 2);
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    /* No inherited fds, and default signal dispositions (the watcher ignores SIGTERM/SIGPIPE itself). */
    sigset_t all, none;
    sigfillset(&all); sigemptyset(&none);
    posix_spawnattr_setsigdefault(&attr, &all);
    posix_spawnattr_setsigmask(&attr, &none);
    posix_spawnattr_setflags(&attr, POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK);
    pid_t pid; int status = 0;
    int rc = posix_spawn(&pid, argv[0], &actions, &attr, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attr);
    if (rc != 0) { applied = -1; return -1; }
    pid_t waited;
    do { waited = waitpid(pid, &status, 0); } while (waited < 0 && errno == EINTR);
    if (waited != pid || !WIFEXITED(status) || WEXITSTATUS(status) != 0) { applied = -1; return -1; }
    applied = value;
    return 0;
}

/* Restore 0 with one retry; returns 0 on success. */
static int restore(void) {
    if (apply(0) == 0) return 0;
    applied = -1;
    return apply(0);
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
    close(clients[i].fd); /* closing removes its EVFILT_READ */
    pid_t pid = clients[i].pid;
    clients[i].fd = -1; clients[i].pid = 0; clients[i].holds = 0; clients[i].used = 0;
    if (pid <= 0) return;
    /* EVFILT_PROC is keyed by pid: keep it while another connection of the same process is open. */
    for (int j = 0; j < MAX_CLIENTS; j++) if (clients[j].fd >= 0 && clients[j].pid == pid) return;
    struct kevent ev;
    EV_SET(&ev, pid, EVFILT_PROC, EV_DELETE, 0, 0, NULL);
    kevent(kq, &ev, 1, NULL, 0, NULL);
}

static void drop_pid(pid_t pid) {
    for (int j = 0; j < MAX_CLIENTS; j++)
        if (clients[j].fd >= 0 && clients[j].pid == pid) { clients[j].pid = 0; drop(j); }
}

/* Non-blocking reply; a peer that cannot take 3-4 bytes is dropped. */
static int reply(int i, int ok) {
    const char *text = ok ? "ok\n" : "err\n";
    ssize_t len = ok ? 3 : 4;
    if (write(clients[i].fd, text, len) != len) { drop(i); return -1; }
    return 0;
}

static void accept_one(void) {
    int fd = accept(listener, NULL, NULL);
    if (fd < 0) return;
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    int nosig = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosig, sizeof nosig);
    /* Only this user (or root) may talk to it, and only with a known pid to watch. */
    uid_t euid; gid_t egid;
    pid_t pid = 0; socklen_t len = sizeof pid;
    if (getpeereid(fd, &euid, &egid) != 0 || (euid != geteuid() && euid != 0) ||
        getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) != 0 || pid <= 0) { close(fd); return; }
    int slot = -1;
    for (int i = 0; i < MAX_CLIENTS; i++) if (clients[i].fd < 0) { slot = i; break; }
    if (slot < 0) { close(fd); return; }
    clients[slot].fd = fd; clients[slot].pid = pid; clients[slot].holds = 0; clients[slot].used = 0;
    clients[slot].id = ++next_id;
    struct kevent ev[2], out[2];
    /* A reused fd number in the same kevent batch is told apart by this id. */
    EV_SET(&ev[0], fd, EVFILT_READ, EV_ADD | EV_RECEIPT, 0, 0, (void *)clients[slot].id);
    /* udata 0: a NOTE_EXIT drops every connection of that pid (see drop_pid). */
    EV_SET(&ev[1], pid, EVFILT_PROC, EV_ADD | EV_RECEIPT, NOTE_EXIT, 0, NULL);
    /* EV_RECEIPT: kevent returns only the two receipts, never drains pending events. */
    int r = kevent(kq, ev, 2, out, 2, NULL);
    int ok = r == 2;
    for (int i = 0; ok && i < r; i++) if ((out[i].flags & EV_ERROR) && out[i].data != 0) ok = 0;
    if (!ok) drop(slot); /* includes ESRCH: the peer already exited */
}

static void command(int i, const char *line, size_t length, int eof) {
    if (length == 4 && memcmp(line, "lock", 4) == 0) {
        if (clients[i].holds) { drop(i); return; } /* one lock per connection */
        if (eof) { drop(i); return; }               /* peer already gone: nothing to hold */
        if (apply(1) == 0) { clients[i].holds = 1; reply(i, 1); }
        else reply(i, 0);
    } else if (length == 7 && memcmp(line, "recover", 7) == 0) {
        int ok = 1;
        if (holders() == 0) { applied = -1; ok = restore() == 0; }
        if (!eof) reply(i, ok);
    } else drop(i);
}

static void read_one(int i, int eof) {
    char buffer[64];
    ssize_t n = read(clients[i].fd, buffer, sizeof buffer);
    if (n < 0 && (errno == EAGAIN || errno == EINTR)) return;
    if (n <= 0) { drop(i); return; }
    int fd = clients[i].fd;
    for (ssize_t k = 0; k < n && clients[i].fd == fd; k++) {
        if (buffer[k] != '\n') {
            if (buffer[k] == 0 || clients[i].used + 1 >= sizeof clients[i].line) { drop(i); return; }
            clients[i].line[clients[i].used++] = buffer[k];
            continue;
        }
        size_t length = clients[i].used; clients[i].used = 0;
        command(i, clients[i].line, length, eof && k == n - 1);
    }
}

/* Reads SleepDisabled only on the login path, through dlopen, so the lock path never maps
 * CoreFoundation/IOKit (smaller footprint while a lock is held). 1 set, 0 clear, -1 unknown. */
static int sleep_disabled_now(void) {
#ifdef DEEPWORK_POWER_TEST
    const char *flag = getenv("DEEPWORK_POWER_FLAG");
    if (flag && *flag) {
        char c = 0; int fd = open(flag, O_RDONLY);
        if (fd < 0) return -1;
        ssize_t n = read(fd, &c, 1); close(fd);
        return n == 1 && (c == '0' || c == '1') ? c - '0' : -1;
    }
#endif
    void *cf = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY);
    void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
    if (!cf || !io) return -1;
    const void *(*copy)(void) = (const void *(*)(void))dlsym(io, "IOPMCopySystemPowerSettings");
    const void *(*create)(const void *, const char *, unsigned) = (const void *(*)(const void *, const char *, unsigned))dlsym(cf, "CFStringCreateWithCString");
    const void *(*get)(const void *, const void *) = (const void *(*)(const void *, const void *))dlsym(cf, "CFDictionaryGetValue");
    unsigned char (*truthy)(const void *) = (unsigned char (*)(const void *))dlsym(cf, "CFBooleanGetValue");
    unsigned long (*type_of)(const void *) = (unsigned long (*)(const void *))dlsym(cf, "CFGetTypeID");
    unsigned long (*bool_type)(void) = (unsigned long (*)(void))dlsym(cf, "CFBooleanGetTypeID");
    unsigned long (*number_type)(void) = (unsigned long (*)(void))dlsym(cf, "CFNumberGetTypeID");
    unsigned char (*number)(const void *, long, void *) = (unsigned char (*)(const void *, long, void *))dlsym(cf, "CFNumberGetValue");
    void (*release)(const void *) = (void (*)(const void *))dlsym(cf, "CFRelease");
    if (!copy || !create || !get || !truthy || !type_of || !bool_type || !number_type || !number || !release) return -1;
    const void *settings = copy();
    if (!settings) return -1;
    const void *key = create(NULL, "SleepDisabled", 0x08000100 /* kCFStringEncodingUTF8 */);
    if (!key) { release(settings); return -1; }
    const void *value = get(settings, key);
    int result = 0;
    if (value) {
        if (type_of(value) == bool_type()) result = truthy(value) ? 1 : 0;
        else if (type_of(value) == number_type()) { int n = 1; number(value, 9 /* kCFNumberIntType */, &n); result = n != 0; }
        else result = -1;
    }
    release(key); release(settings);
    return result;
}

/* The guard: a held lock whose flag reads 0 is written again. Unknown (-1) is left alone. */
static void guard_check(void) {
    if (holders() == 0 || sleep_disabled_now() != 0) return;
    applied = -1;
    apply(1);
}

/* Arms the guard's timer and the power-source notification while a lock is held; removes them otherwise. */
static void guard_update(void) {
    int want = holders() > 0 && applied == 1;
    if (want == guarding) return;
    guarding = want;
    long seconds = GUARD_SECONDS;
#ifdef DEEPWORK_POWER_TEST
    const char *period = getenv("DEEPWORK_POWER_GUARD");
    if (period && atol(period) > 0) seconds = atol(period);
#endif
    struct kevent ev;
    EV_SET(&ev, GUARD_TIMER, EVFILT_TIMER, want ? EV_ADD : EV_DELETE, NOTE_SECONDS | NOTE_BACKGROUND, seconds, NULL);
    kevent(kq, &ev, 1, NULL, 0, NULL);
    if (want && power_fd < 0 && notify_register_file_descriptor("com.apple.system.powersources.source", &power_fd, 0, &power_token) == NOTIFY_STATUS_OK) {
        fcntl(power_fd, F_SETFL, fcntl(power_fd, F_GETFL) | O_NONBLOCK);
        EV_SET(&ev, power_fd, EVFILT_READ, EV_ADD, 0, 0, (void *)(intptr_t)POWER_UDATA);
        kevent(kq, &ev, 1, NULL, 0, NULL);
    } else if (!want && power_fd >= 0) {
        notify_cancel(power_token); /* closes power_fd, which removes its EVFILT_READ */
        power_fd = -1; power_token = -1;
    }
}

static void power_changed(void) {
    int token;
    while (read(power_fd, &token, sizeof token) == (ssize_t)sizeof token) {}
    guard_check();
}

static int listener_pending(void) {
    struct pollfd p = {listener, POLLIN, 0};
    int r;
    do { r = poll(&p, 1, 0); } while (r < 0 && errno == EINTR);
    return r == 1;
}

/* No holders and no clients: restore 0 and leave, unless a connection arrived meanwhile. */
static int finish_or_continue(void) {
    if (holders() == 0 && applied != 0) {
        int now = applied == 1 ? 1 : sleep_disabled_now();
        if (now == 0) applied = 0;
        else { applied = -1; if (restore() != 0 && now == 1) _exit(1); }
    }
    if (listener_pending()) return 1;
    _exit(0);
}

/* SIGTERM/SIGINT/SIGHUP (logout, launchctl bootout): the watcher is going away, so nobody would be left
 * to restore the flag. Always 0; a holder that is still alive reconnects and launchd starts a new watcher. */
static void stop_now(void) {
    applied = -1;
    _exit(restore() == 0 ? 0 : 1);
}

int main(int argc, char **argv) {
#ifdef DEEPWORK_POWER_TEST
    if (argc == 3 && strcmp(argv[1], "--listen-fd") == 0) listener = atoi(argv[2]);
#else
    (void)argc; (void)argv;
#endif
    if (listener < 0) {
        int *fds = NULL; size_t count = 0;
        if (launch_activate_socket("Listener", &fds, &count) != 0 || count < 1) return 0; /* never a respawn loop */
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
    /* RunAtLoad (login) or a restart after a crash: started with no pending connection means nobody
     * holds the lock, so a SleepDisabled=1 left behind is restored to 0, and the watcher exits.
     * Exit 1 if that fails while the flag is known set, so launchd tries again. */
    if (!listener_pending()) {
        /* A few spaced attempts, then exit 0 either way: a permanent failure (no sudoers rule) must never
         * become a launchd restart loop. Deep Work's own launch recovery tries again later. */
        for (int attempt = 0; attempt < 3 && sleep_disabled_now() != 0; attempt++) {
            applied = -1;
            if (apply(0) == 0) break;
            nanosleep(&(struct timespec){0, 300000000}, NULL);
        }
        return 0;
    }
    for (;;) {
        struct kevent got[8];
        /* Infinite wait in steady state; a short timeout only while some client has not sent a command. */
        struct timespec handshake = {HANDSHAKE_SECONDS, 0};
        int n = kevent(kq, NULL, 0, got, 8, connected() > holders() ? &handshake : NULL);
        if (n < 0) { if (errno == EINTR) continue; stop_now(); }
        if (n == 0) { for (int i = 0; i < MAX_CLIENTS; i++) if (clients[i].fd >= 0 && !clients[i].holds) drop(i); }
        for (int k = 0; k < n; k++) {
            if (got[k].filter == EVFILT_SIGNAL) stop_now();
            else if (got[k].filter == EVFILT_PROC) drop_pid((pid_t)got[k].ident);
            else if (got[k].filter == EVFILT_TIMER) guard_check();
            else if ((intptr_t)got[k].udata == POWER_UDATA) power_changed();
            else if ((intptr_t)got[k].udata == -1) accept_one();
            else for (int i = 0; i < MAX_CLIENTS; i++)
                if (clients[i].fd == (int)got[k].ident && clients[i].id == (uintptr_t)got[k].udata) { read_one(i, (got[k].flags & EV_EOF) != 0); break; }
        }
        if (holders() == 0 && applied == 1) { applied = -1; if (restore() != 0) _exit(1); }
        guard_update();
        if (connected() == 0) finish_or_continue();
    }
}
