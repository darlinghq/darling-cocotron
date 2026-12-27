/* CoreGraphics macOS backend: the library of the host provider and the locks around it.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#include "CGSMacOSHost.h"

#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>

int cgs_host_api_load(cgs_host_api *api, const char *path, const char **missing) {
    void *lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (lib == NULL) {
        *missing = path;
        return -1;
    }
    static const struct {
        const char *name;
        size_t offset;
    } symbols[] = {
        {"dh_connect", offsetof(cgs_host_api, connect)},
        {"dh_disconnect", offsetof(cgs_host_api, disconnect)},
        {"dh_doorbell_port", offsetof(cgs_host_api, doorbell_port)},
        {"dh_window_create", offsetof(cgs_host_api, window_create)},
        {"dh_window_set", offsetof(cgs_host_api, window_set)},
        {"dh_window_destroy", offsetof(cgs_host_api, window_destroy)},
        {"dh_screen_info", offsetof(cgs_host_api, screen_info)},
        {"dh_present", offsetof(cgs_host_api, present)},
        {"dh_next_event", offsetof(cgs_host_api, next_event)},
    };
    for (size_t i = 0; i < sizeof symbols / sizeof symbols[0]; i++) {
        void *symbol = dlsym(lib, symbols[i].name);
        if (symbol == NULL) {
            *missing = symbols[i].name;
            return -1;
        }
        memcpy((char *) api + symbols[i].offset, &symbol, sizeof symbol);
    }
    return 0;
}

cgs_host *cgs_host_connect(const char *path, void *(*retain)(void *), void (*release)(void *), int32_t *status) {
    cgs_host *host = calloc(1, sizeof *host);
    const char *missing;
    if (host == NULL || cgs_host_api_load(&host->api, path, &missing) != 0) {
        free(host);
        *status = CGS_HOST_NO_LIBRARY;
        return NULL;
    }
    host->retain = retain;
    host->release = release;
    pthread_mutex_init(&host->table, NULL);
    *status = host->api.connect(DH_API_VERSION, 0, &host->conn, &host->provider_version, &host->provider_mode);
    if (*status != DH_OK) {
        free(host);
        return NULL;
    }
    return host;
}

void cgs_host_disconnect(cgs_host *host) {
    if (!cgs_host_lost(host))
        host->api.disconnect(host->conn);
    pthread_mutex_destroy(&host->table);
    free(host);
}

int cgs_host_status_is_loss(int32_t status) {
    return status == DH_E_DISCONNECTED || status == DH_E_PROVIDER_GONE;
}

int32_t cgs_host_note(cgs_host *host, int32_t status) {
    if (cgs_host_status_is_loss(status) && !atomic_exchange(&host->lost, 1))
        atomic_store(&host->loss_pending, 1);
    return status;
}

int cgs_host_lost(cgs_host *host) {
    return atomic_load(&host->lost);
}

int cgs_host_take_loss(cgs_host *host) {
    return atomic_exchange(&host->loss_pending, 0);
}

int32_t cgs_host_screen_info(cgs_host *host, uint32_t index, dh_screen_info_t *out) {
    return cgs_host_lost(host) ? DH_E_DISCONNECTED : cgs_host_note(host, host->api.screen_info(host->conn, index, out));
}

int32_t cgs_host_doorbell(cgs_host *host, uint32_t channel, uint32_t *port) {
    return cgs_host_lost(host) ? DH_E_DISCONNECTED
                               : cgs_host_note(host, host->api.doorbell_port(host->conn, channel, port));
}

int32_t cgs_host_drain(cgs_host *host, uint32_t channel, cgs_event_fn fn, void *context) {
    for (;;) {
        dh_event event;
        if (cgs_host_lost(host))
            return DH_E_DISCONNECTED;
        int32_t status = cgs_host_note(host, host->api.next_event(host->conn, channel, &event, 0));
        if (status != DH_OK || fn(&event, context))
            return status;
    }
}
