/* Copyright (C) 2026 Lubos Dolezel. */
#include <dlfcn.h>
#include <mach/mach.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

static int checkUnavailableServer(mach_port_t server,
                                  uint32_t (*getOption)(mach_port_t, int),
                                  uint32_t (*getFrames)(mach_port_t),
                                  const char *phase)
{
    uint32_t option = getOption(server, 2);
    uint32_t frames = getFrames(server);
    printf("invalid server option %s=%u frames=%u\n", phase, option, frames);
    return option == 0 && frames == 0;
}

int main(void)
{
    alarm(10);
    const char *path = "/System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore";
    void *library = dlopen(path, RTLD_NOW);
    if (!library)
        return 2;

    uint32_t (*getOption)(mach_port_t, int) = dlsym(library, "CARenderServerGetDebugOption");
    void (*setOption)(mach_port_t, int, int) = dlsym(library, "CARenderServerSetDebugOption");
    uint32_t (*getFrames)(mach_port_t) = dlsym(library, "CARenderServerGetFrameCounter");
    if (!getOption || !setOption || !getFrames)
        return 3;

    // This port has a receive right only and cannot address any render server.
    mach_port_t server = MACH_PORT_NULL;
    if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &server) != KERN_SUCCESS)
        return 4;

    int before = checkUnavailableServer(server, getOption, getFrames, "before");
    setOption(server, 2, 1);
    int after = checkUnavailableServer(server, getOption, getFrames, "after");
    mach_port_mod_refs(mach_task_self(), server, MACH_PORT_RIGHT_RECEIVE, -1);
    dlclose(library);
    return before && after ? 0 : 1;
}
