/* Capability probe for KernelSU's public ioctl transport. No manager identity
 * changes, global profile changes, or su grants. UAPI references: docs/compatibility.md. */
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

struct info { uint32_t version, flags, features, uapi; };
struct uid_flag { uint32_t uid; uint8_t value; uint8_t padding[3]; };
/* v4 layout on arm64; do not write other versions or unknown future UAPIs. */
struct profile {
    uint32_t version;
    char key[256];
    int32_t uid;
    uint8_t allow_su;
    uint8_t padding[7];
    uint8_t config[512];
};
_Static_assert(sizeof(struct profile) == 784, "profile ABI size");
_Static_assert(offsetof(struct profile, config) == 272, "profile ABI offset");
static int fd = -1;
static struct info kernel;

static int error(const char *code, const char *reason) {
    fprintf(stderr, "%s: %s\n", code, reason);
    return 1;
}
static int driver_fd(void) {
    DIR *dir = opendir("/proc/self/fd");
    if (dir) {
        struct dirent *entry;
        while ((entry = readdir(dir))) {
            char *end, path[96], target[256];
            long candidate = strtol(entry->d_name, &end, 10);
            if (*end || candidate < 0 || candidate > 65535) continue;
            snprintf(path, sizeof(path), "/proc/self/fd/%ld", candidate);
            ssize_t size = readlink(path, target, sizeof(target)-1);
            if (size < 0) continue;
            target[size] = 0;
            if (strstr(target, "[ksu_driver]")) { closedir(dir); return (int)candidate; }
        }
        closedir(dir);
    }
    /* Public install-fd handshake. These magic values cannot request a reboot. */
    int result = -1;
    syscall(__NR_reboot, 0xDEADBEEF, 0xCAFEBABE, 0, &result);
    return result;
}
static int flag(unsigned nr, uint32_t uid, uint8_t *out) {
    struct uid_flag value = { .uid = uid, .value = 0xff };
    if (ioctl(fd, _IOC(_IOC_READ|_IOC_WRITE, 'K', nr, 0), &value)) return -1;
    if (value.value > 1) { errno = EPROTO; return -1; }
    *out = value.value;
    return 0;
}
static bool valid_profile(const struct profile *p, const char *key, int uid) {
    return p->version == 4 && p->uid == uid && p->allow_su == 0 &&
           memchr(p->key, 0, sizeof(p->key)) && !strcmp(p->key, key) &&
           p->config[0] <= 1 && p->config[1] <= 1;
}
static int profile_ioctl(unsigned nr, struct profile *profile) {
    /* Place the known structure immediately before a protected page. A fork
     * copying a larger private ABI gets EFAULT instead of corrupting memory. */
    long page = sysconf(_SC_PAGESIZE);
    if (page < (long)sizeof(*profile)) { errno = EINVAL; return -1; }
    void *region = mmap(NULL, page*2, PROT_NONE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0);
    if (region == MAP_FAILED) return -1;
    if (mprotect(region, page, PROT_READ|PROT_WRITE)) { munmap(region, page*2); return -1; }
    void *buffer = (char*)region + page - sizeof(*profile);
    memcpy(buffer, profile, sizeof(*profile));
    unsigned direction = nr == 11 ? _IOC_READ|_IOC_WRITE : _IOC_WRITE;
    int result = ioctl(fd, _IOC(direction, 'K', nr, 0), buffer);
    int saved = errno;
    if (!result && nr == 11) memcpy(profile, buffer, sizeof(*profile));
    munmap(region, page*2); errno = saved;
    return result;
}
static int save_backup(const char *dir, const char *key, const struct profile *p) {
    char path[1024];
    if (snprintf(path, sizeof(path), "%s/%s-%d.profile", dir, key, p->uid) >= (int)sizeof(path)) {
        errno = ENAMETOOLONG; return -1;
    }
    int backup = open(path, O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW, 0600);
    if (backup < 0) return -1;
    ssize_t size = write(backup, p, sizeof(*p));
    int synced = fsync(backup);
    close(backup);
    if (size != sizeof(*p) || synced) { unlink(path); return -1; }
    return 0;
}
int main(int argc, char **argv) {
    if (getuid() != 0) return error("E_ROOT", "root execution required");
    fd = driver_fd();
    if (fd < 0) return error("E_KSU_TRANSPORT", "no usable KernelSU ioctl transport; legacy or restricted kernel");
    if (ioctl(fd, _IOR('K', 2, struct info), &kernel)) {
        memset(&kernel, 0, sizeof(kernel));
        if (ioctl(fd, _IOC(_IOC_READ, 'K', 2, 0), &kernel))
            return error("E_KSU_INFO", "kernel information interface unavailable");
        kernel.uapi = 0;
    }
    printf("ksu_version=%u\nuapi=%u\n", kernel.version, kernel.uapi);
    if (argc == 2 && !strcmp(argv[1], "probe")) return 0;
    if (argc == 2 && !strcmp(argv[1], "default")) {
        uint8_t hidden;
        if (flag(9, 9999, &hidden)) return error("E_KSU_QUERY", "cannot query default non-root mount policy");
        printf("default_umount_modules=%u\n", hidden);
        return hidden ? error("E_NEW_APP_POLICY", "a newly registered camera would inherit hidden mounts; no app uid exists yet") : 0;
    }
    if (argc < 4 || (strcmp(argv[1], "check") && strcmp(argv[1], "ensure") && strcmp(argv[1], "restore")))
        return error("E_ARGUMENT", "usage: probe | check PACKAGE UID | ensure PACKAGE UID BACKUP_DIR");
    const char *key = argv[2];
    if (!*key || strlen(key) >= 256 || strspn(key, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._") != strlen(key))
        return error("E_ARGUMENT", "invalid package name");
    char *end;
    long uid = strtol(argv[3], &end, 10);
    if (*end || uid < 10000 || uid > 2147483647) return error("E_UID", "invalid application uid");
    if (!strcmp(argv[1], "restore")) {
        if (argc != 5 || kernel.uapi < 2 || kernel.uapi > 6)
            return error("E_PROFILE_RESTORE", "unsupported restore ABI");
        struct profile original;
        int input = open(argv[4], O_RDONLY|O_NOFOLLOW);
        struct stat st;
        if (input < 0 || fstat(input, &st) || st.st_uid != 0 || (st.st_mode & 077) ||
            st.st_size != sizeof(original) || read(input, &original, sizeof(original)) != sizeof(original))
            return error("E_PROFILE_RESTORE", "invalid private backup");
        close(input);
        if (!valid_profile(&original, key, uid) || profile_ioctl(12, &original))
            return error("E_PROFILE_RESTORE", "kernel refused original profile restore");
        struct profile verify = { .version = 4, .uid = uid };
        strcpy(verify.key, key);
        if (profile_ioctl(11, &verify) || memcmp(&verify, &original, sizeof(verify)))
            return error("E_PROFILE_RESTORE", "restore readback mismatch");
        printf("result=restored\n"); return 0;
    }
    uint8_t root, umount;
    if (flag(8, uid, &root) || flag(9, uid, &umount))
        return error("E_KSU_QUERY", "cannot verify effective app root/mount policy");
    printf("package=%s\nuid=%ld\nroot_granted=%u\numount_modules=%u\n", key, uid, root, umount);
    if (root) return error("E_APP_ROOT", "camera/launcher has root permission; remove that grant before installation");
    if (!strcmp(argv[1], "check")) return umount ? error("E_APP_HIDDEN", "module mounts hidden from this app") : 0;
    if (argc != 5) return error("E_ARGUMENT", "backup directory required");
    /* Already-correct effective policy works even where writes are manager-only. */
    struct profile before = { .version = 4, .uid = uid };
    strcpy(before.key, key);
    bool supported = kernel.uapi >= 2 && kernel.uapi <= 6;
    int got = supported ? profile_ioctl(11, &before) : -1;
    if (got) printf("profile_read_errno=%d\n", supported ? errno : 0);
    if (!got) printf("profile_schema_version=%u\n", before.version);
    if (!supported || got || !valid_profile(&before, key, uid)) {
        printf("profile_write=unavailable\n");
        if (!umount) { printf("result=effective-policy-verified\n"); return 0; }
        return error("E_PROFILE_ACCESS", "app mounts hidden and no verified writable v4 profile interface; manager-only/unknown ABI");
    }
    if (!before.config[0] && !before.config[1]) { printf("result=custom-policy-verified\n"); return 0; }
    if (save_backup(argv[4], key, &before)) return error("E_PROFILE_BACKUP", "cannot back up original profile; no change made");
    struct profile after = before;
    after.config[0] = 0; /* non-root use_default */
    after.config[1] = 0; /* non-root umount_modules */
    if (profile_ioctl(12, &after))
        return error("E_PROFILE_WRITE", "kernel refused targeted profile update");
    struct profile readback = { .version = 4, .uid = uid };
    strcpy(readback.key, key);
    if (profile_ioctl(11, &readback) ||
        memcmp(&after, &readback, sizeof(after)) || flag(8, uid, &root) ||
        flag(9, uid, &umount) || root || umount) {
        int restored = profile_ioctl(12, &before);
        return error(restored ? "E_PROFILE_ROLLBACK" : "E_PROFILE_READBACK", "profile verification failed; original restore attempted");
    }
    printf("result=targeted-policy-updated\n");
    return 0;
}
