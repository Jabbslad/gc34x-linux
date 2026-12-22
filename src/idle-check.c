/* No CUDA or NVML setters. Read back the selected device after driver load. */
#define _POSIX_C_SOURCE 200809L
#include <nvml.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define TRY(expr) do { nvmlReturn_t rc = (expr); if (rc != NVML_SUCCESS) { \
    fprintf(stderr, "%s: %s\n", #expr, nvmlErrorString(rc)); return 1; } } while (0)

int main(int argc, char **argv)
{
    if (argc != 2 || (strcmp(argv[1], "0000:96:00.0") && strcmp(argv[1], "0000:6b:00.0"))) {
        fputs("Expected a reviewed GC34X GPU address\n", stderr);
        return 1;
    }
    nvmlDevice_t dev;
    TRY(nvmlInit_v2());
    TRY(nvmlDeviceGetHandleByPciBusId_v2(argv[1], &dev));
    for (int i=0; i<3; ++i) {
        unsigned int graphics, memory, watts_mw, gen, width, replay;
        nvmlEnableState_t persistence;
        nvmlDevicePowerMizerModes_v1_t mode = {0};
        nvmlPstates_t p;
        TRY(nvmlDeviceGetPowerMizerMode_v1(dev,&mode));
        TRY(nvmlDeviceGetPersistenceMode(dev,&persistence));
        TRY(nvmlDeviceGetCurrPcieLinkGeneration(dev,&gen));
        TRY(nvmlDeviceGetCurrPcieLinkWidth(dev,&width));
        TRY(nvmlDeviceGetPcieReplayCounter(dev,&replay));
        TRY(nvmlDeviceGetPerformanceState(dev,&p));
        TRY(nvmlDeviceGetClockInfo(dev,NVML_CLOCK_GRAPHICS,&graphics));
        TRY(nvmlDeviceGetClockInfo(dev,NVML_CLOCK_MEM,&memory));
        TRY(nvmlDeviceGetPowerUsage(dev,&watts_mw));
        printf("Gen %u x%u, P%d, graphics/memory %u/%u MHz, %.2f W, mode %u, persistence %d, replays %u\n",
               gen,width,(int)p,graphics,memory,watts_mw/1000.,mode.currentMode,(int)persistence,replay);
        if (gen!=4 || width!=4 || replay || persistence!=NVML_FEATURE_ENABLED ||
            mode.currentMode!=NVML_POWER_MIZER_MODE_ADAPTIVE || p!=NVML_PSTATE_8 ||
            !graphics || graphics>300 || !memory || memory>500) {
            fputs("Expected an idle GPU: Adaptive P8, Gen 4 x4, no replays.\n",stderr);
            return 1;
        }
        if (i<2) sleep(1);
    }
    TRY(nvmlShutdown());
    return 0;
}
