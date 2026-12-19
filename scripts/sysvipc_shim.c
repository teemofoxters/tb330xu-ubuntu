#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ipc.h>
#include <sys/mman.h>
#include <sys/sem.h>
#include <sys/shm.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/*
 * Userspace SysV IPC (semget/semop/semtimedop/semctl + shmget/shmat/shmdt/shmctl)
 * LD_PRELOAD shim for kernels compiled with CONFIG_SYSVIPC=n (e.g. Android GKI 6.6).
 *
 * Uses a single cross-process shared-memory table in /dev/shm/sysvipc_shim_v1.dat
 * with PTHREAD_PROCESS_SHARED mutex+condvar, plus per-segment files in /dev/shm/.
 *
 * Note: keep all shared struct fields fixed-width so 32-bit (i386) and 64-bit
 * (x86_64) processes (like 32-bit steam + 64-bit steamwebhelper) can share it
 * cleanly, except mutex/cond which are per-architecture; Steam's own semaphores
 * are per-process or same-arch.
 */

#define MAX_SEM_SETS 256
#define MAX_SEMS_PER_SET 16
#define MAX_SHM_SEGS 256

#if defined(__i386__)
#define SHIM_SEM_FILE "/dev/shm/sysvipc_sem32_v1.dat"
#else
#define SHIM_SEM_FILE "/dev/shm/sysvipc_sem64_v1.dat"
#endif

struct sem_set {
    int32_t in_use;
    int32_t id;
    int32_t key;
    int32_t nsems;
    int32_t vals[MAX_SEMS_PER_SET];
    int32_t pids[MAX_SEMS_PER_SET];
};

struct sem_table {
    uint32_t magic;
    pthread_mutex_t lock;
    pthread_cond_t cond;
    int32_t next_id;
    struct sem_set sets[MAX_SEM_SETS];
};

static struct sem_table *g_sem = NULL;
static pthread_mutex_t g_init_lock = PTHREAD_MUTEX_INITIALIZER;

static struct sem_table *get_sem_table(void) {
    if (__builtin_expect(g_sem != NULL, 1))
        return g_sem;
    pthread_mutex_lock(&g_init_lock);
    if (g_sem == NULL) {
        int fd = open(SHIM_SEM_FILE, O_RDWR | O_CREAT, 0666);
        if (fd >= 0) {
            struct stat st;
            int need_init = 0;
            if (fstat(fd, &st) == 0 && (size_t)st.st_size < sizeof(struct sem_table)) {
                if (ftruncate(fd, sizeof(struct sem_table)) == 0)
                    need_init = 1;
            }
            void *p = mmap(NULL, sizeof(struct sem_table), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
            close(fd);
            if (p != MAP_FAILED) {
                struct sem_table *t = (struct sem_table *)p;
                if (need_init || t->magic != 0x53454D31u) {
                    memset(t, 0, sizeof(*t));
                    pthread_mutexattr_t ma;
                    pthread_mutexattr_init(&ma);
                    pthread_mutexattr_setpshared(&ma, PTHREAD_PROCESS_SHARED);
                    pthread_mutexattr_setrobust(&ma, PTHREAD_MUTEX_ROBUST);
                    pthread_mutex_init(&t->lock, &ma);
                    pthread_mutexattr_destroy(&ma);

                    pthread_condattr_t ca;
                    pthread_condattr_init(&ca);
                    pthread_condattr_setpshared(&ca, PTHREAD_PROCESS_SHARED);
                    pthread_cond_init(&t->cond, &ca);
                    pthread_condattr_destroy(&ca);

                    t->next_id = 1;
                    t->magic = 0x53454D31u;
                }
                g_sem = t;
            }
        }
    }
    pthread_mutex_unlock(&g_init_lock);
    return g_sem;
}

static void lock_sem(struct sem_table *t) {
    int rc = pthread_mutex_lock(&t->lock);
    if (rc == EOWNERDEAD)
        pthread_mutex_consistent(&t->lock);
}

static struct sem_set *find_sem_by_id(struct sem_table *t, int semid) {
    for (int i = 0; i < MAX_SEM_SETS; i++) {
        if (t->sets[i].in_use && t->sets[i].id == semid)
            return &t->sets[i];
    }
    return NULL;
}

int semget(key_t key, int nsems, int semflg) {
    struct sem_table *t = get_sem_table();
    if (!t) { errno = ENOMEM; return -1; }
    if (nsems < 0 || nsems > MAX_SEMS_PER_SET) { errno = EINVAL; return -1; }

    lock_sem(t);
    if (key != IPC_PRIVATE) {
        for (int i = 0; i < MAX_SEM_SETS; i++) {
            if (t->sets[i].in_use && t->sets[i].key == (int32_t)key) {
                if ((semflg & IPC_CREAT) && (semflg & IPC_EXCL)) {
                    pthread_mutex_unlock(&t->lock);
                    errno = EEXIST;
                    return -1;
                }
                int id = t->sets[i].id;
                pthread_mutex_unlock(&t->lock);
                return id;
            }
        }
        if (!(semflg & IPC_CREAT)) {
            pthread_mutex_unlock(&t->lock);
            errno = ENOENT;
            return -1;
        }
    }

    if (nsems == 0) {
        pthread_mutex_unlock(&t->lock);
        errno = EINVAL;
        return -1;
    }

    int slot = -1;
    for (int i = 0; i < MAX_SEM_SETS; i++) {
        if (!t->sets[i].in_use) { slot = i; break; }
    }
    if (slot < 0) {
        pthread_mutex_unlock(&t->lock);
        errno = ENOSPC;
        return -1;
    }

    struct sem_set *s = &t->sets[slot];
    memset(s, 0, sizeof(*s));
    s->in_use = 1;
    s->id = t->next_id++;
    s->key = (int32_t)key;
    s->nsems = nsems;
    int id = s->id;
    pthread_mutex_unlock(&t->lock);
    return id;
}

int semtimedop(int semid, struct sembuf *sops, size_t nsops, const struct timespec *timeout) {
    struct sem_table *t = get_sem_table();
    if (!t) { errno = ENOMEM; return -1; }
    if (!sops || nsops == 0) { errno = EINVAL; return -1; }

    struct timespec abs_ts;
    if (timeout) {
        clock_gettime(CLOCK_REALTIME, &abs_ts);
        abs_ts.tv_sec += timeout->tv_sec;
        abs_ts.tv_nsec += timeout->tv_nsec;
        if (abs_ts.tv_nsec >= 1000000000L) {
            abs_ts.tv_sec += 1;
            abs_ts.tv_nsec -= 1000000000L;
        }
    }

    lock_sem(t);
    for (;;) {
        struct sem_set *s = find_sem_by_id(t, semid);
        if (!s) {
            pthread_mutex_unlock(&t->lock);
            errno = EIDRM;
            return -1;
        }
        int can_apply = 1;
        for (size_t i = 0; i < nsops; i++) {
            if (sops[i].sem_num >= s->nsems) {
                pthread_mutex_unlock(&t->lock);
                errno = EFBIG;
                return -1;
            }
            int v = s->vals[sops[i].sem_num];
            int op = sops[i].sem_op;
            if (op == 0 && v != 0) { can_apply = 0; break; }
            if (op < 0 && v + op < 0) { can_apply = 0; break; }
        }
        if (can_apply) {
            pid_t me = getpid();
            for (size_t i = 0; i < nsops; i++) {
                s->vals[sops[i].sem_num] += sops[i].sem_op;
                s->pids[sops[i].sem_num] = (int32_t)me;
            }
            pthread_cond_broadcast(&t->cond);
            pthread_mutex_unlock(&t->lock);
            return 0;
        }
        for (size_t i = 0; i < nsops; i++) {
            if (sops[i].sem_flg & IPC_NOWAIT) {
                pthread_mutex_unlock(&t->lock);
                errno = EAGAIN;
                return -1;
            }
        }
        int rc = timeout ? pthread_cond_timedwait(&t->cond, &t->lock, &abs_ts)
                         : pthread_cond_wait(&t->cond, &t->lock);
        if (rc == EOWNERDEAD)
            pthread_mutex_consistent(&t->lock);
        else if (rc == ETIMEDOUT) {
            pthread_mutex_unlock(&t->lock);
            errno = EAGAIN;
            return -1;
        }
    }
}

int semop(int semid, struct sembuf *sops, size_t nsops) {
    return semtimedop(semid, sops, nsops, NULL);
}

union semun_shim {
    int val;
    struct semid_ds *buf;
    unsigned short *array;
};

int semctl(int semid, int semnum, int cmd, ...) {
    struct sem_table *t = get_sem_table();
    if (!t) { errno = ENOMEM; return -1; }

    va_list ap;
    union semun_shim arg;
    memset(&arg, 0, sizeof(arg));
    int base_cmd = cmd & ~0x100; /* strip IPC_64 */
    if (base_cmd == SETVAL || base_cmd == GETALL || base_cmd == SETALL || base_cmd == IPC_STAT || base_cmd == IPC_SET) {
        va_start(ap, cmd);
        arg = va_arg(ap, union semun_shim);
        va_end(ap);
    }

    lock_sem(t);
    struct sem_set *s = find_sem_by_id(t, semid);
    if (!s) {
        pthread_mutex_unlock(&t->lock);
        errno = EINVAL;
        return -1;
    }

    int ret = 0;
    switch (base_cmd) {
        case IPC_RMID:
            s->in_use = 0;
            pthread_cond_broadcast(&t->cond);
            break;
        case SETVAL:
            if (semnum < 0 || semnum >= s->nsems) { ret = -1; errno = EINVAL; }
            else { s->vals[semnum] = arg.val; pthread_cond_broadcast(&t->cond); }
            break;
        case GETVAL:
            if (semnum < 0 || semnum >= s->nsems) { ret = -1; errno = EINVAL; }
            else ret = s->vals[semnum];
            break;
        case GETPID:
            if (semnum < 0 || semnum >= s->nsems) { ret = -1; errno = EINVAL; }
            else ret = s->pids[semnum];
            break;
        case GETALL:
            if (!arg.array) { ret = -1; errno = EFAULT; }
            else for (int i = 0; i < s->nsems; i++) arg.array[i] = (unsigned short)s->vals[i];
            break;
        case SETALL:
            if (!arg.array) { ret = -1; errno = EFAULT; }
            else {
                for (int i = 0; i < s->nsems; i++) s->vals[i] = arg.array[i];
                pthread_cond_broadcast(&t->cond);
            }
            break;
        case GETNCNT:
        case GETZCNT:
            ret = 0;
            break;
        case IPC_STAT:
            if (arg.buf) {
                memset(arg.buf, 0, sizeof(*arg.buf));
                arg.buf->sem_nsems = s->nsems;
                arg.buf->sem_perm.mode = 0666;
            }
            break;
        case IPC_SET:
            ret = 0;
            break;
        default:
            ret = 0;
            break;
    }
    pthread_mutex_unlock(&t->lock);
    return ret;
}

/* ---- SysV Shared Memory (shmget/shmat/shmdt/shmctl) via /dev/shm ---- */
struct shm_local {
    int in_use;
    int id;
    void *addr;
    size_t size;
};
static struct shm_local g_shm[MAX_SHM_SEGS];
static pthread_mutex_t g_shm_lock = PTHREAD_MUTEX_INITIALIZER;
static int g_shm_seq = 1;

static void shm_path(int id, char *buf, size_t n) {
    snprintf(buf, n, "/dev/shm/sysvipc_shm_%d", id);
}

int shmget(key_t key, size_t size, int shmflg) {
    pthread_mutex_lock(&g_shm_lock);
    int id;
    if (key == IPC_PRIVATE) {
        id = ((int)getpid() << 12) ^ (g_shm_seq++);
        if (id <= 0) id = -id + 1;
    } else {
        id = (int)(key & 0x7fffffff);
        if (id == 0) id = 1;
    }
    char path[128];
    shm_path(id, path, sizeof(path));
    int flags = O_RDWR;
    if (shmflg & IPC_CREAT) flags |= O_CREAT;
    if ((shmflg & IPC_CREAT) && (shmflg & IPC_EXCL)) flags |= O_EXCL;
    int fd = open(path, flags, 0666);
    if (fd < 0) {
        pthread_mutex_unlock(&g_shm_lock);
        return -1;
    }
    if (size > 0) {
        struct stat st;
        if (fstat(fd, &st) == 0 && (size_t)st.st_size < size) {
            if (ftruncate(fd, (off_t)size) < 0) {
                close(fd);
                pthread_mutex_unlock(&g_shm_lock);
                return -1;
            }
        }
    }
    close(fd);
    pthread_mutex_unlock(&g_shm_lock);
    return id;
}

void *shmat(int shmid, const void *shmaddr, int shmflg) {
    char path[128];
    shm_path(shmid, path, sizeof(path));
    int prot = (shmflg & SHM_RDONLY) ? PROT_READ : (PROT_READ | PROT_WRITE);
    int fd = open(path, (shmflg & SHM_RDONLY) ? O_RDONLY : O_RDWR);
    if (fd < 0) return (void *)-1;
    struct stat st;
    if (fstat(fd, &st) < 0 || st.st_size <= 0) {
        close(fd);
        errno = EINVAL;
        return (void *)-1;
    }
    size_t sz = (size_t)st.st_size;
    void *p = mmap((void *)shmaddr, sz, prot, MAP_SHARED, fd, 0);
    close(fd);
    if (p == MAP_FAILED) return (void *)-1;

    pthread_mutex_lock(&g_shm_lock);
    for (int i = 0; i < MAX_SHM_SEGS; i++) {
        if (!g_shm[i].in_use) {
            g_shm[i].in_use = 1;
            g_shm[i].id = shmid;
            g_shm[i].addr = p;
            g_shm[i].size = sz;
            break;
        }
    }
    pthread_mutex_unlock(&g_shm_lock);
    return p;
}

int shmdt(const void *shmaddr) {
    pthread_mutex_lock(&g_shm_lock);
    for (int i = 0; i < MAX_SHM_SEGS; i++) {
        if (g_shm[i].in_use && g_shm[i].addr == shmaddr) {
            munmap(g_shm[i].addr, g_shm[i].size);
            g_shm[i].in_use = 0;
            pthread_mutex_unlock(&g_shm_lock);
            return 0;
        }
    }
    pthread_mutex_unlock(&g_shm_lock);
    return 0;
}

int shmctl(int shmid, int cmd, struct shmid_ds *buf) {
    char path[128];
    shm_path(shmid, path, sizeof(path));
    int base_cmd = cmd & ~0x100;
    if (base_cmd == IPC_RMID) {
        unlink(path);
        return 0;
    }
    if (base_cmd == IPC_STAT && buf) {
        struct stat st;
        if (stat(path, &st) < 0) return -1;
        memset(buf, 0, sizeof(*buf));
        buf->shm_segsz = (size_t)st.st_size;
        buf->shm_perm.mode = 0666;
        return 0;
    }
    return 0;
}
