// SPDX-License-Identifier: GPL-3.0-or-later

// libidroid_vulkan.so: the Vulkan loader shim of a gpu-host given --driver DIR
// (gpu-host.cpp, use_driver). Metal2Vulkan opens libvulkan.so.1; this shim is loaded
// first and exports vkGetInstanceProcAddr.
//
// There are two mutually exclusive routes:
// - IDROID_VULKAN_ICD_PATH: directly dlopen an app-private Mesa ICD (PanVK) and forward
//   Vulkan calls to vk_icdGetInstanceProcAddr. This is not an Android HWVulkan HAL swap.
// - Otherwise: open Android's system Vulkan loader through libadrenotools and replace
//   its vendor ICD with the custom HAL driver in IDROID_VULKAN_DRIVER_DIR (Turnip).
//   Android's system loader still owns presentation and VK_ANDROID_native_buffer.
// The direct ICD handle is kept alive for the host's lifetime.
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#include <adrenotools/driver.h>

typedef void (*VoidFunction)(void);
typedef VoidFunction (*GetInstanceProcAddr)(void* instance, const char* name);

static GetInstanceProcAddr target;
static void *icd_handle;  // Keep a directly loaded ICD alive for the host's lifetime.
static pthread_once_t once = PTHREAD_ONCE_INIT;


static void open_loader(void) {
    // PanVK is a Mesa Vulkan ICD, not an Android HWVulkan HAL module. Load its
    // application-loadable ICD entry point directly instead of sending it through
    // libadrenotools' Adreno HAL replacement path.
    const char* icd = getenv("IDROID_VULKAN_ICD_PATH");
    if (icd && *icd) {
        icd_handle = dlopen(icd, RTLD_NOW | RTLD_LOCAL);
        if (!icd_handle) {
            fprintf(stderr, "libidroid_vulkan: cannot load ICD %s: %s\n", icd, dlerror());
            return;  // Do not fall through to Turnip when PanVK was explicitly requested.
        }
        // PanVK's direct-load smoke test negotiates ICD interface version 5
        // before requesting vkCreateInstance and the remaining entry points.
        typedef int32_t (*NegotiateLoaderICDInterfaceVersion)(uint32_t *version);
        NegotiateLoaderICDInterfaceVersion negotiate =
            (NegotiateLoaderICDInterfaceVersion)dlsym(
                icd_handle, "vk_icdNegotiateLoaderICDInterfaceVersion");
        if (!negotiate) {
            fprintf(stderr, "libidroid_vulkan: ICD %s has no loader negotiation entry point: %s\\n",
                    icd, dlerror());
            dlclose(icd_handle);
            icd_handle = NULL;
            return;
        }
        uint32_t interface_version = 5;
        int32_t negotiation_result = negotiate(&interface_version);
        if (negotiation_result != 0) {
            fprintf(stderr, "libidroid_vulkan: ICD %s rejected loader interface 5 (result=%d)\\n",
                    icd, negotiation_result);
            dlclose(icd_handle);
            icd_handle = NULL;
            return;
        }

        target = (GetInstanceProcAddr)dlsym(icd_handle, "vk_icdGetInstanceProcAddr");
        if (!target)
            target = (GetInstanceProcAddr)dlsym(icd_handle, "vkGetInstanceProcAddr");
        if (!target) {
            fprintf(stderr, "libidroid_vulkan: ICD %s has no ICD entry point: %s\\n", icd, dlerror());
            dlclose(icd_handle);
            icd_handle = NULL;
            return;
        }
        fprintf(stderr, "libidroid_vulkan: direct ICD loaded: %s (loader interface %u)\\n",
                icd, interface_version);
        return;
    }

    const char* dir = getenv("IDROID_VULKAN_DRIVER_DIR");
    const char* hooks = getenv("IDROID_VULKAN_HOOK_DIR");
    const char* name = getenv("IDROID_VULKAN_DRIVER_NAME");
    if (!name) name = "libvulkan_freedreno.so";
    void* loader = NULL;
    if (dir && hooks)
        loader = adrenotools_open_libvulkan(RTLD_NOW, ADRENOTOOLS_DRIVER_CUSTOM, NULL, hooks, dir,
                                            name, NULL, NULL);
    if (loader) {
        fprintf(stderr, "libidroid_vulkan: the driver %s%s\n", dir, name);
    } else {
        fprintf(stderr, "libidroid_vulkan: no driver %s%s: the system's\n", dir ? dir : "", name);
        loader = dlopen("libvulkan.so", RTLD_NOW | RTLD_LOCAL);
    }
    if (loader) target = (GetInstanceProcAddr)dlsym(loader, "vkGetInstanceProcAddr");
}

__attribute__((visibility("default"))) VoidFunction vkGetInstanceProcAddr(void* instance,
                                                                          const char* name) {
    pthread_once(&once, open_loader);
    return target ? target(instance, name) : NULL;
}
