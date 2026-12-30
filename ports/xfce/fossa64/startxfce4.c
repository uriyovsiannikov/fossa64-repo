// Start one local X.Org session as the console user. The live image
// supervises this program via init, just like the normal console shell.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/fossa64.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static char runtime[] = "/tmp/xfce-XXXXXX";

static int
directory(const char *path)
{
	struct stat info;
	if (mkdir(path, 0700) && errno != EEXIST)
		return -1;
	if (stat(path, &info))
		return -1;
	if (!S_ISDIR(info.st_mode) || info.st_uid != getuid()) {
		errno = EACCES;
		return -1;
	}
	return 0;
}

static int
write_authority(const char *path)
{
	// A FamilyWild Xauthority record with a fresh MIT-MAGIC-COOKIE-1.
	// X.Org selects the display number only after reading its arguments.
	unsigned char record[] = {
		0xff, 0xff, 0, 0, 0, 0, 0, 18,
		'M','I','T','-','M','A','G','I','C','-','C','O','O','K','I','E','-','1',
		0, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	};
	int fd = open("/dev/urandom", O_RDONLY);
	if (fd < 0)
		return -1;
	ssize_t n = read(fd, record + sizeof(record) - 16, 16);
	close(fd);
	if (n != 16)
		return -1;
	fd = open(path, O_CREAT | O_EXCL | O_WRONLY, 0600);
	if (fd < 0)
		return -1;
	n = write(fd, record, sizeof(record));
	int result = close(fd);
	return n == sizeof(record) ? result : -1;
}

static int
wait_for(pid_t pid)
{
	int status;
	pid_t child;
	do {
		child = waitpid(pid, &status, 0);
	} while (child < 0 && errno == EINTR);
	return child == pid && WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}

static void
stop(pid_t pid)
{
	if (pid <= 0)
		return;
	kill(pid, SIGTERM);
	for (int i = 0; i < 100; ++i) {
		pid_t child = waitpid(pid, NULL, WNOHANG);
		if (child == pid || (child < 0 && errno == ECHILD))
			return;
		usleep(20000);
	}
	kill(pid, SIGKILL);
	wait_for(pid);
}

static void
reap_clients(void)
{
	// Fossa64 reparents descendants to their nearest living ancestor.
	// Give clients time to handle the X and bus disconnects, then
	// collect their exit statuses before returning to the login shell.
	for (int i = 0; i < 100; ++i) {
		pid_t child;
		do {
			child = waitpid(-1, NULL, WNOHANG);
		} while (child > 0 || (child < 0 && errno == EINTR));
		if (child < 0)
			return;
		usleep(20000);
	}
}

static int
pixbuf_cache(const char *path)
{
	int fd = open(path, O_CREAT | O_EXCL | O_WRONLY, 0600);
	if (fd < 0)
		return -1;
	pid_t pid = fork();
	if (pid == 0) {
		if (dup2(fd, STDOUT_FILENO) < 0)
			_exit(126);
		close(fd);
		execl("/usr/bin/gdk-pixbuf-query-loaders", "gdk-pixbuf-query-loaders", NULL);
		_exit(127);
	}
	close(fd);
	return pid > 0 && wait_for(pid) == 0 ? 0 : -1;
}

// Wait for the server's own readiness notification, including both
// separate writes that X.Org makes for the number and newline.
static pid_t
start_server(char **argv, char option[48], const char *prefix, char *reply, size_t capacity)
{
	int pipefd[2];
	if (pipe(pipefd))
		return -1;
	snprintf(option, 48, "%s%d", prefix, pipefd[1]);
	pid_t pid = fork();
	if (!pid) {
		close(pipefd[0]);
		execv(argv[0], argv);
		perror(argv[0]);
		_exit(127);
	}
	close(pipefd[1]);
	size_t used = 0;
	struct pollfd event = { .fd = pipefd[0], .events = POLLIN };
	while (pid > 0 && used + 1 < capacity) {
		if (poll(&event, 1, 20000) < 1)
			break;
		ssize_t n = read(pipefd[0], reply + used, capacity - 1 - used);
		if (n <= 0)
			break;
		used += n;
		if (reply[used - 1] == '\n') {
			close(pipefd[0]);
			reply[used - 1] = 0;
			return pid;
		}
	}
	close(pipefd[0]);
	fprintf(stderr, "startxfce4: %s did not become ready\n", argv[0]);
	stop(pid);
	return -1;
}

static int
desktop(void)
{
	static const char *const env[][2] = {
		{"FONTCONFIG_FILE", "/usr/etc/fonts/fonts.conf"},
		{"GDK_BACKEND", "x11"}, {"NO_AT_BRIDGE", "1"},
		{"GSETTINGS_BACKEND", "memory"}, {"LANG", "C.UTF-8"},
		{"XDG_CURRENT_DESKTOP", "XFCE"}, {"XDG_SESSION_TYPE", "x11"},
		{"XDG_CONFIG_DIRS", "/usr/etc/xdg"}, {"XDG_DATA_DIRS", "/usr/share"},
		{"XDG_MENU_PREFIX", "xfce-"}, {"XDG_RUNTIME_DIR", runtime},
	};
	struct os_framebuffer_info fb;
	const char *home = getenv("HOME");
	if (!home || home[0] != '/' || getenv("DISPLAY") || getuid() == 0 || !isatty(0)) {
		fputs("startxfce4: run from a user console with HOME set\n", stderr);
		return 1;
	}
	if (access("/usr/lib/ld-fossa64.so.1", X_OK)) {
		fputs("startxfce4: missing desktop loader, reinstall xfce\n", stderr);
		return 1;
	}
	if (chdir(home) || directory(".config") || directory(".cache") ||
	    directory("Desktop") || os_framebuffer_info(&fb)) {
		perror("startxfce4: console setup");
		return 1;
	}
	int lock = open(".cache/xfce-console.lock", O_RDWR | O_CREAT | O_CLOEXEC, 0600);
	if (lock < 0 || flock(lock, LOCK_EX | LOCK_NB)) {
		perror("startxfce4: console lock");
		return 1;
	}
	if (directory("/tmp/.X11-unix") || directory("/tmp/.ICE-unix") || !mkdtemp(runtime)) {
		perror("startxfce4: socket directories");
		return 1;
	}

	char auth[64], pixbuf[64], geometry[48], address[96], option[48], bus_address[256];
	char display[32] = ":";
	pid_t server = -1, bus = -1, session = -1;
	int result = 1;
	snprintf(auth, sizeof(auth), "%s/Xauthority", runtime);
	snprintf(pixbuf, sizeof(pixbuf), "%s/loaders.cache", runtime);
	snprintf(geometry, sizeof(geometry), "%lux%lux24", (unsigned long)fb.width, (unsigned long)fb.height);
	snprintf(address, sizeof(address), "--address=unix:path=%s/bus", runtime);
	for (size_t i = 0; i < sizeof(env) / sizeof(env[0]); ++i)
		if (setenv(env[i][0], env[i][1], 1))
			goto done;
	if (setenv("XAUTHORITY", auth, 1) || write_authority(auth)) {
		perror("startxfce4: Xauthority");
		goto done;
	}
	if (setenv("GDK_PIXBUF_MODULE_FILE", pixbuf, 1) || pixbuf_cache(pixbuf)) {
		fputs("startxfce4: could not initialize image loaders\n", stderr);
		goto done;
	}
	char *dbus[] = {"/usr/bin/dbus-daemon", "--nofork", "--config-file=/usr/etc/dbus-1/xfce.conf",
	    address, option, NULL};
	bus = start_server(dbus, option, "--print-address=", bus_address, sizeof(bus_address));
	if (bus < 0 || setenv("DBUS_SESSION_BUS_ADDRESS", bus_address, 1))
		goto done;

	char *xorg[] = {"/usr/bin/Xfossa", "-displayfd", option, "-screen", "0", geometry,
	    "-auth", auth, "-nolisten", "tcp", "-noreset", "-dumbSched", NULL};
	server = start_server(xorg, option, "", display + 1, sizeof(display) - 1);
	if (server < 0 || setenv("DISPLAY", display, 1))
		goto done;
	fprintf(stderr, "startxfce4: starting Xfce on %s as uid %u\n", display, getuid());
	session = fork();
	if (!session) {
		execl("/usr/bin/xfce4-session", "xfce4-session", NULL);
		perror("xfce4-session");
		_exit(127);
	}
	if (session < 0)
		goto done;
	for (;;) {
		int status;
		pid_t pid = wait(&status);
		if (pid < 0 && errno == EINTR)
			continue;
		if (pid < 0 || pid == bus || pid == session || pid == server) {
			if (pid == session)
				session = -1;
			if (pid == server)
				server = -1;
			if (pid == bus)
				bus = -1;
			if (pid > 0 && WIFEXITED(status))
				result = WEXITSTATUS(status);
			break;
		}
	}
done:
	stop(server);
	stop(session);
	stop(bus);
	reap_clients();
	const char *files[] = {"Xauthority", "loaders.cache", "ICEauthority", "ice.lock", "bus"};
	for (size_t i = 0; i < sizeof(files) / sizeof(files[0]); ++i) {
		char path[64];
		snprintf(path, sizeof(path), "%s/%s", runtime, files[i]);
		unlink(path);
	}
	rmdir(runtime);
	return result;
}

int
main(int argc, char **argv)
{
	if (argc == 1)
		return desktop();
	if (argc != 2 || strcmp(argv[1], "--console"))
		return 2;
	// Keep the login environment intact for the shell after logout.
	pid_t pid = fork();
	if (!pid)
		_exit(desktop());
	if (pid > 0)
		wait_for(pid);
	fputs("Xfce stopped. Run startxfce4 to start another session.\n", stderr);
	execl("/bin/sh", "sh", NULL);
	execl("/rescue/sh", "sh", NULL);
	return 127;
}
