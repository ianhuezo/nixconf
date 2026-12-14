#define _GNU_SOURCE
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vk_layer.h>
#include <vulkan/vulkan.h>

#include "cliprect_frag.h"
#include "cliprect_vert.h"
#include "color_frag.h"
#include "color_vert.h"
#include "mask_frag.h"
#include "shadow_frag.h"
#include "shadow_vert.h"

#define LAYER_NAME "VK_LAYER_QS_shader_swap"
#define EXPORT __attribute__((visibility("default")))
#define MAX_DEVS 64
#define MAX_MODS 64

typedef struct {
    size_t size;
    uint64_t hash;
} Stock;

typedef struct {
    const char *name;
    Stock vs, fs;
    const uint32_t *vsCode, *fsCode;
    size_t vsSize, fsSize;
    int announced;
} Pair;

static Pair pairs[] = {
    { "MultiEffect shadow", { 1572, 0xa0df02c63190056eull }, { 4744, 0x0feb52f24f52eb85ull }, shadow_vert, shadow_frag, sizeof shadow_vert, sizeof shadow_frag, 0 },
    { "MultiEffect color", { 1232, 0x96f6b592c9b95d71ull }, { 3196, 0x85abc573dea82fd2ull }, color_vert, color_frag, sizeof color_vert, sizeof color_frag, 0 },
    { "MultiEffect mask", { 1232, 0x96f6b592c9b95d71ull }, { 4040, 0xc2e61cd1d173e50dull }, color_vert, mask_frag, sizeof color_vert, sizeof mask_frag, 0 },
    { "Quickshell ClippingRectangle", { 1108, 0xf1497f596c6b9aafull }, { 1784, 0x29c910bf99a80823ull }, cliprect_vert, cliprect_frag, sizeof cliprect_vert, sizeof cliprect_frag, 0 },
};

#define NPAIRS (sizeof pairs / sizeof *pairs)

typedef struct {
    VkShaderModule module;
    uint64_t hash;
} Mod;

typedef struct {
    VkDevice dev;
    PFN_vkGetDeviceProcAddr gdpa;
    PFN_vkCreateShaderModule createShaderModule;
    PFN_vkDestroyShaderModule destroyShaderModule;
    PFN_vkCreateGraphicsPipelines createGraphicsPipelines;
    PFN_vkDestroyDevice destroyDevice;
    Mod mods[MAX_MODS];
    VkShaderModule vs[NPAIRS], fs[NPAIRS];
} Dev;

static PFN_vkGetInstanceProcAddr nextGipa;
static VkInstance lastInstance;
static Dev devs[MAX_DEVS];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static uint64_t fnv1a(const void *p, size_t n)
{
    const uint8_t *b = p;
    uint64_t h = 0xcbf29ce484222325ull;
    for (size_t i = 0; i < n; i++) {
        h ^= b[i];
        h *= 0x100000001b3ull;
    }
    return h;
}

static Dev *findDev(VkDevice d)
{
    Dev *r = NULL;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < MAX_DEVS; i++)
        if (devs[i].dev == d) {
            r = &devs[i];
            break;
        }
    pthread_mutex_unlock(&lock);
    return r;
}

static uint64_t moduleHash(Dev *e, VkShaderModule m)
{
    uint64_t h = 0;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < MAX_MODS; i++)
        if (e->mods[i].module == m) {
            h = e->mods[i].hash;
            break;
        }
    pthread_mutex_unlock(&lock);
    return h;
}

static int isStock(size_t size, uint64_t hash)
{
    for (size_t i = 0; i < NPAIRS; i++)
        if ((pairs[i].vs.size == size && pairs[i].vs.hash == hash) || (pairs[i].fs.size == size && pairs[i].fs.hash == hash))
            return 1;
    return 0;
}

static VkShaderModule replacement(Dev *e, const uint32_t *code, size_t size, VkShaderModule *slot)
{
    if (!*slot) {
        VkShaderModuleCreateInfo ci = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = size, .pCode = code };
        if (e->createShaderModule(e->dev, &ci, NULL, slot) != VK_SUCCESS)
            *slot = VK_NULL_HANDLE;
    }
    return *slot;
}

static VKAPI_ATTR VkResult VKAPI_CALL swapCreateInstance(const VkInstanceCreateInfo *ci, const VkAllocationCallbacks *a, VkInstance *inst)
{
    VkLayerInstanceCreateInfo *li = (VkLayerInstanceCreateInfo *)ci->pNext;
    while (li && !(li->sType == VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO && li->function == VK_LAYER_LINK_INFO))
        li = (VkLayerInstanceCreateInfo *)li->pNext;
    if (!li)
        return VK_ERROR_INITIALIZATION_FAILED;
    nextGipa = li->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    li->u.pLayerInfo = li->u.pLayerInfo->pNext;
    PFN_vkCreateInstance create = (PFN_vkCreateInstance)nextGipa(NULL, "vkCreateInstance");
    VkResult r = create(ci, a, inst);
    if (r != VK_SUCCESS)
        return r;
    lastInstance = *inst;
    const char *layers = getenv("VK_INSTANCE_LAYERS");
    if (layers && !strcmp(layers, LAYER_NAME))
        unsetenv("VK_INSTANCE_LAYERS");
    return r;
}

static VKAPI_ATTR VkResult VKAPI_CALL swapCreateDevice(VkPhysicalDevice pd, const VkDeviceCreateInfo *ci, const VkAllocationCallbacks *a, VkDevice *dev)
{
    VkLayerDeviceCreateInfo *li = (VkLayerDeviceCreateInfo *)ci->pNext;
    while (li && !(li->sType == VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO && li->function == VK_LAYER_LINK_INFO))
        li = (VkLayerDeviceCreateInfo *)li->pNext;
    if (!li)
        return VK_ERROR_INITIALIZATION_FAILED;
    PFN_vkGetInstanceProcAddr gipa = li->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    PFN_vkGetDeviceProcAddr gdpa = li->u.pLayerInfo->pfnNextGetDeviceProcAddr;
    li->u.pLayerInfo = li->u.pLayerInfo->pNext;
    PFN_vkCreateDevice create = (PFN_vkCreateDevice)gipa(lastInstance, "vkCreateDevice");
    VkResult r = create(pd, ci, a, dev);
    if (r != VK_SUCCESS)
        return r;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < MAX_DEVS; i++)
        if (!devs[i].dev) {
            memset(&devs[i], 0, sizeof devs[i]);
            devs[i].dev = *dev;
            devs[i].gdpa = gdpa;
            devs[i].createShaderModule = (PFN_vkCreateShaderModule)gdpa(*dev, "vkCreateShaderModule");
            devs[i].destroyShaderModule = (PFN_vkDestroyShaderModule)gdpa(*dev, "vkDestroyShaderModule");
            devs[i].createGraphicsPipelines = (PFN_vkCreateGraphicsPipelines)gdpa(*dev, "vkCreateGraphicsPipelines");
            devs[i].destroyDevice = (PFN_vkDestroyDevice)gdpa(*dev, "vkDestroyDevice");
            break;
        }
    pthread_mutex_unlock(&lock);
    return r;
}

static VKAPI_ATTR void VKAPI_CALL swapDestroyDevice(VkDevice d, const VkAllocationCallbacks *a)
{
    Dev *e = findDev(d);
    if (!e)
        return;
    for (size_t i = 0; i < NPAIRS; i++) {
        if (e->vs[i])
            e->destroyShaderModule(d, e->vs[i], NULL);
        if (e->fs[i])
            e->destroyShaderModule(d, e->fs[i], NULL);
    }
    PFN_vkDestroyDevice destroy = e->destroyDevice;
    pthread_mutex_lock(&lock);
    e->dev = NULL;
    pthread_mutex_unlock(&lock);
    destroy(d, a);
}

static VKAPI_ATTR VkResult VKAPI_CALL swapCreateShaderModule(VkDevice d, const VkShaderModuleCreateInfo *ci, const VkAllocationCallbacks *a, VkShaderModule *m)
{
    Dev *e = findDev(d);
    VkResult r = e->createShaderModule(d, ci, a, m);
    if (r != VK_SUCCESS)
        return r;
    uint64_t h = fnv1a(ci->pCode, ci->codeSize);
    if (!isStock(ci->codeSize, h))
        return r;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < MAX_MODS; i++)
        if (!e->mods[i].module) {
            e->mods[i] = (Mod){ *m, h };
            break;
        }
    pthread_mutex_unlock(&lock);
    return r;
}

static VKAPI_ATTR void VKAPI_CALL swapDestroyShaderModule(VkDevice d, VkShaderModule m, const VkAllocationCallbacks *a)
{
    Dev *e = findDev(d);
    pthread_mutex_lock(&lock);
    for (int i = 0; i < MAX_MODS; i++)
        if (e->mods[i].module == m)
            e->mods[i].module = VK_NULL_HANDLE;
    pthread_mutex_unlock(&lock);
    e->destroyShaderModule(d, m, a);
}

static VKAPI_ATTR VkResult VKAPI_CALL swapCreateGraphicsPipelines(VkDevice d, VkPipelineCache cache, uint32_t n, const VkGraphicsPipelineCreateInfo *infos,
                                                                 const VkAllocationCallbacks *a, VkPipeline *out)
{
    Dev *e = findDev(d);
    VkGraphicsPipelineCreateInfo *copy = NULL;
    VkPipelineShaderStageCreateInfo **stageCopies = calloc(n, sizeof *stageCopies);
    for (uint32_t i = 0; i < n; i++) {
        int vsAt = -1, fsAt = -1;
        for (uint32_t s = 0; s < infos[i].stageCount; s++) {
            if (infos[i].pStages[s].stage == VK_SHADER_STAGE_VERTEX_BIT)
                vsAt = (int)s;
            else if (infos[i].pStages[s].stage == VK_SHADER_STAGE_FRAGMENT_BIT)
                fsAt = (int)s;
        }
        if (vsAt < 0 || fsAt < 0)
            continue;
        uint64_t vh = moduleHash(e, infos[i].pStages[vsAt].module), fh = moduleHash(e, infos[i].pStages[fsAt].module);
        if (!vh || !fh)
            continue;
        for (size_t p = 0; p < NPAIRS; p++) {
            Pair *pr = &pairs[p];
            if (pr->vs.hash != vh || pr->fs.hash != fh)
                continue;
            VkShaderModule vs = replacement(e, pr->vsCode, pr->vsSize, &e->vs[p]);
            VkShaderModule fs = replacement(e, pr->fsCode, pr->fsSize, &e->fs[p]);
            if (!vs || !fs)
                break;
            if (!copy) {
                copy = malloc(n * sizeof *copy);
                memcpy(copy, infos, n * sizeof *copy);
            }
            stageCopies[i] = malloc(infos[i].stageCount * sizeof **stageCopies);
            memcpy(stageCopies[i], infos[i].pStages, infos[i].stageCount * sizeof **stageCopies);
            stageCopies[i][vsAt].module = vs;
            stageCopies[i][fsAt].module = fs;
            copy[i].pStages = stageCopies[i];
            if (!__atomic_exchange_n(&pr->announced, 1, __ATOMIC_RELAXED))
                fprintf(stderr, "qs-shader-swap: replacing the %s shaders\n", pr->name);
            break;
        }
    }
    VkResult r = e->createGraphicsPipelines(d, cache, n, copy ? copy : infos, a, out);
    for (uint32_t i = 0; i < n; i++)
        free(stageCopies[i]);
    free(stageCopies);
    free(copy);
    return r;
}

static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL swapGetDeviceProcAddr(VkDevice d, const char *name);

static PFN_vkVoidFunction deviceHook(const char *name)
{
    if (!strcmp(name, "vkGetDeviceProcAddr"))
        return (PFN_vkVoidFunction)swapGetDeviceProcAddr;
    if (!strcmp(name, "vkCreateShaderModule"))
        return (PFN_vkVoidFunction)swapCreateShaderModule;
    if (!strcmp(name, "vkDestroyShaderModule"))
        return (PFN_vkVoidFunction)swapDestroyShaderModule;
    if (!strcmp(name, "vkCreateGraphicsPipelines"))
        return (PFN_vkVoidFunction)swapCreateGraphicsPipelines;
    if (!strcmp(name, "vkDestroyDevice"))
        return (PFN_vkVoidFunction)swapDestroyDevice;
    return NULL;
}

static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL swapGetInstanceProcAddr(VkInstance inst, const char *name)
{
    if (!strcmp(name, "vkGetInstanceProcAddr"))
        return (PFN_vkVoidFunction)swapGetInstanceProcAddr;
    if (!strcmp(name, "vkCreateInstance"))
        return (PFN_vkVoidFunction)swapCreateInstance;
    if (!strcmp(name, "vkCreateDevice"))
        return (PFN_vkVoidFunction)swapCreateDevice;
    PFN_vkVoidFunction hook = deviceHook(name);
    if (hook)
        return hook;
    return nextGipa ? nextGipa(inst, name) : NULL;
}

static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL swapGetDeviceProcAddr(VkDevice d, const char *name)
{
    PFN_vkVoidFunction hook = deviceHook(name);
    if (hook)
        return hook;
    Dev *e = findDev(d);
    return e ? e->gdpa(d, name) : NULL;
}

EXPORT VKAPI_ATTR VkResult VKAPI_CALL vkNegotiateLoaderLayerInterfaceVersion(VkNegotiateLayerInterface *p)
{
    if (p->loaderLayerInterfaceVersion > 2)
        p->loaderLayerInterfaceVersion = 2;
    p->pfnGetInstanceProcAddr = swapGetInstanceProcAddr;
    p->pfnGetDeviceProcAddr = swapGetDeviceProcAddr;
    p->pfnGetPhysicalDeviceProcAddr = NULL;
    return VK_SUCCESS;
}
