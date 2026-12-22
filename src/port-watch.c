/* Optional GC34X diagnostic, not a workload or a replacement for stress.guard.
 * Sample only the Intel downstream port. No GPU access, no config writes.
 * Keep input and output separate: redirect stdout to a private file as the user.
 */
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <linux/pci_regs.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

enum { EXPRESS = 0xc0, AER = 0x100, PERIOD_US = 50000 };
enum { LIMIT_S = 120 };

static int64_t usec(clockid_t clock_id)
{
    struct timespec t;
    if (clock_gettime(clock_id, &t)) { perror("clock_gettime"); exit(1); }
    return (int64_t)t.tv_sec * 1000000 + t.tv_nsec / 1000;
}

static uint32_t reg(int fd, off_t off, int size)
{
    unsigned char b[4] = {0};
    if (pread(fd, b, size, off) != size) {
        fprintf(stderr, "read failed at %#lx, UTC us=%" PRId64 "\n",
                (unsigned long)off, usec(CLOCK_REALTIME));
        exit(1);
    }
    uint32_t value = b[0] | b[1] << 8 | b[2] << 16 | (uint32_t)b[3] << 24;
    if (value == (UINT32_MAX >> (8 * (4 - size)))) {
        fprintf(stderr, "unavailable register at %#lx, UTC us=%" PRId64 "\n",
                (unsigned long)off, usec(CLOCK_REALTIME));
        exit(1);
    }
    return value;
}

int main(int argc, char **argv)
{
    if (argc != 2 || (strcmp(argv[1], "0000:95:00.0") && strcmp(argv[1], "0000:6a:00.0"))) {
        fputs("Expected a reviewed GC34X downstream port\n", stderr);
        return 1;
    }
    char path[80];
    snprintf(path, sizeof(path), "/sys/bus/pci/devices/%s/config", argv[1]);
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) { perror(path); return 1; }
    if (reg(fd, 0, 4) != 0x57868086 || reg(fd, EXPRESS, 1) != PCI_CAP_ID_EXP ||
        (reg(fd, EXPRESS + PCI_EXP_FLAGS, 2) & PCI_EXP_FLAGS_TYPE) != PCI_EXP_TYPE_DOWNSTREAM << 4 ||
        reg(fd, AER, 2) != PCI_EXT_CAP_ID_ERR ||
        !(reg(fd, EXPRESS + PCI_EXP_LNKCAP, 4) & PCI_EXP_LNKCAP_DLLLARC)) {
        fputs("Not the expected JHL9480 downstream port layout\n", stderr);
        return 1;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    printf("# %s, CE and UE are sticky status words, not counts\n", argv[1]);
    puts("utc_start_us,mono_start_us,mono_end_us,link_before,ce,ue,link_after");
    const int64_t start = usec(CLOCK_MONOTONIC);
    uint32_t initial_ce = 0;
    int64_t fault_at = 0;
    for (unsigned i = 0; ; ++i) {
        int64_t t = usec(CLOCK_MONOTONIC);
        if (t - start >= LIMIT_S * 1000000LL || (fault_at && t - fault_at >= 1000000)) break;
        int64_t utc = usec(CLOCK_REALTIME);
        uint32_t a = reg(fd, EXPRESS + PCI_EXP_LNKSTA, 2);
        uint32_t ce = reg(fd, AER + PCI_ERR_COR_STATUS, 4);
        uint32_t ue = reg(fd, AER + PCI_ERR_UNCOR_STATUS, 4);
        uint32_t b = reg(fd, EXPRESS + PCI_EXP_LNKSTA, 2);
        printf("%" PRId64 ",%" PRId64 ",%" PRId64 ",%04x,%08x,%08x,%04x\n",
               utc, t, usec(CLOCK_MONOTONIC), a, ce, ue, b);
        if (ferror(stdout)) return 1;
        if (!i) initial_ce = ce;
        if ((!i && ue) || !(a & b & PCI_EXP_LNKSTA_DLLLA)) {
            fputs("Pre-existing UE or inactive link; stopping trace\n", stderr);
            return 2;
        }
        /* A correctable bit can precede a UE. Keep a second of bridge-only
         * evidence, not an extra second of workload. Never signal the worker. */
        if (!fault_at && (ue || (ce & ~initial_ce))) {
            fault_at = t;
            fputs("New port error; recording up to 1 s of follow-up\n", stderr);
        }
        struct timespec delay = { .tv_nsec = PERIOD_US * 1000 };
        while (nanosleep(&delay, &delay)) {
            if (errno != EINTR) { perror("nanosleep"); return 1; }
        }
    }
    return fault_at ? 2 : 0;
}
