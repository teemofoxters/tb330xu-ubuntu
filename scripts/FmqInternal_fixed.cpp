#include <cstdio>
#include <cstdlib>
#include <string>
#include <sys/syscall.h>
#include <unistd.h>
#include <linux/memfd.h>

extern "C" int ashmem_create_region(const char* name, size_t size) {
    int fd = (int)syscall(__NR_memfd_create, name ? name : "fmq", MFD_CLOEXEC);
    if (fd < 0) return -1;
    if (ftruncate(fd, (off_t)size) != 0) { close(fd); return -1; }
    return fd;
}
extern "C" int ashmem_set_prot_region(int fd, int prot) {
    (void)fd; (void)prot; return 0;
}

namespace android {
namespace hardware {
namespace details {
void check(bool exp) {
    if (!exp) { std::fprintf(stderr, "FMQ CHECK FAILED\n"); std::abort(); }
}
void check(bool exp, const char* message) {
    if (!exp) { std::fprintf(stderr, "FMQ CHECK FAILED: %s\n", message ? message : ""); std::abort(); }
}
void logError(const std::string& message) {
    std::fprintf(stderr, "FMQ ERROR: %s\n", message.c_str());
}
void errorWriteLog(int tag, const char* info) {
    std::fprintf(stderr, "FMQ TAG %#x: %s\n", tag, info ? info : "");
}
}
}
}
