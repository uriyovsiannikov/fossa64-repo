// libICE uses hard links for locking, which SilliconFS does not have.
// Serialize the session manager's updates to its private authority file
// with an advisory lock held across exec until the real iceauth exits.
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/file.h>
#include <unistd.h>

int
main(int argc, char **argv)
{
	const char *dir = getenv("XDG_RUNTIME_DIR");
	char path[256];
	char *args[18] = {"iceauth", "-i"};

	if (!dir || dir[0] != '/' || argc > 16 ||
	    snprintf(path, sizeof(path), "%s/ice.lock", dir) >= (int)sizeof(path))
		return 1;
	int fd = open(path, O_CREAT | O_RDWR, 0600);
	if (fd < 0 || flock(fd, LOCK_EX) < 0) {
		perror("iceauth lock");
		return 1;
	}
	for (int i = 1; i < argc; ++i)
		args[i + 1] = argv[i];
	execv("/usr/libexec/iceauth", args);
	perror("iceauth");
	return 1;
}
