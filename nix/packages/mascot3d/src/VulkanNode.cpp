#include "MascotNode.h"

#include <QQuickWindow>
#include <QVulkanFunctions>
#include <QVulkanInstance>
#include <QtQuick/qsgtexture_platform.h>

#include <shaderc/shaderc.h>

#include <array>
#include <cmath>
#include <cstring>
#include <functional>

using mascot::builtinShader;
using mascot::maxLights;
using mascot::rgb;

namespace {

constexpr VkFormat colorFormat = VK_FORMAT_R8G8B8A8_UNORM;
constexpr VkSampleCountFlagBits samples = VK_SAMPLE_COUNT_4_BIT;
constexpr VkShaderStageFlags pushStages = VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT;

struct Buffer {
    VkBuffer buffer = VK_NULL_HANDLE;
    VkDeviceMemory memory = VK_NULL_HANDLE;
    void *mapped = nullptr;
};

struct Image {
    VkImage image = VK_NULL_HANDLE;
    VkDeviceMemory memory = VK_NULL_HANDLE;
    VkImageView view = VK_NULL_HANDLE;
    VkSampler sampler = VK_NULL_HANDLE;
};

struct GpuPrimitive {
    Buffer vertices;
    Buffer indices;
    uint32_t count = 0;
    VkIndexType indexType = VK_INDEX_TYPE_UINT16;
    int layout = 0;
    int material = -1;
};

struct FrameBlock {
    float viewProjection[16];
    float light[3];
    float time;
    float ambient[3];
    int32_t lightCount;
    float lightColor[3];
    float pad;
    float lights[maxLights][4];
    float lightColors[maxLights][4];
};
static_assert(sizeof(FrameBlock) == 240);

struct MaterialPush {
    float model[16];
    float color[4];
    float emissive[3];
    float cutoff;
    int32_t alphaMode;
    int32_t skinned;
    int32_t textured;
    int32_t emissiveTextured;
    int32_t unlit;
};
static_assert(sizeof(MaterialPush) == 116);

struct EffectPush {
    float center[3];
    float pad;
    float color[3];
    float pad2;
    float size[2];
};
static_assert(sizeof(EffectPush) == 40);

VkSamplerAddressMode addressMode(int wrap)
{
    switch (wrap) {
    case 0x812F:
        return VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    case 0x8370:
        return VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT;
    default:
        return VK_SAMPLER_ADDRESS_MODE_REPEAT;
    }
}

VkDeviceSize align(VkDeviceSize size, VkDeviceSize alignment)
{
    return (size + alignment - 1) / alignment * alignment;
}

}

class VulkanNode : public MascotNode
{
public:
    using MascotNode::MascotNode;

    ~VulkanNode() override
    {
        if (!m_df)
            return;
        m_df->vkQueueWaitIdle(m_queue);
        releaseGeometry();
        releasePrograms();
        releaseTargets();
        release(m_frameUniforms);
        release(m_zeroBuffer);
        release(m_white);
        collect(true);
        m_df->vkDestroyDescriptorPool(m_device, m_framePool, nullptr);
        m_df->vkDestroyPipelineLayout(m_device, m_pipelineLayout, nullptr);
        for (VkDescriptorSetLayout layout : m_setLayouts)
            m_df->vkDestroyDescriptorSetLayout(m_device, layout, nullptr);
        m_df->vkDestroyRenderPass(m_device, m_renderPass, nullptr);
        shaderc_compiler_release(m_compiler);
    }

    void preprocess() override
    {
        ++m_frame;
        collect(false);
        if (!m_pending)
            return;
        m_pending = false;
        m_window->beginExternalCommands();
        QSGRendererInterface *rif = m_window->rendererInterface();
        VkCommandBuffer cb = *static_cast<VkCommandBuffer *>(rif->getResource(m_window, QSGRendererInterface::CommandListResource));
        if (!m_df)
            init(cb);
        if (m_dirty)
            upload(cb);
        if (m_shadersDirty && m_model)
            compilePrograms();
        ensureTargets();
        render(cb);
        m_window->endExternalCommands();
    }

private:
    void init(VkCommandBuffer cb)
    {
        QSGRendererInterface *rif = m_window->rendererInterface();
        auto *instance = static_cast<QVulkanInstance *>(rif->getResource(m_window, QSGRendererInterface::VulkanInstanceResource));
        m_physical = *static_cast<VkPhysicalDevice *>(rif->getResource(m_window, QSGRendererInterface::PhysicalDeviceResource));
        m_device = *static_cast<VkDevice *>(rif->getResource(m_window, QSGRendererInterface::DeviceResource));
        m_queue = *static_cast<VkQueue *>(rif->getResource(m_window, QSGRendererInterface::CommandQueueResource));
        m_f = instance->functions();
        m_df = instance->deviceFunctions(m_device);
        m_f->vkGetPhysicalDeviceProperties(m_physical, &m_properties);
        m_f->vkGetPhysicalDeviceMemoryProperties(m_physical, &m_memoryProperties);
        m_framesInFlight = std::max(1, m_window->graphicsStateInfo().framesInFlight);
        m_compiler = shaderc_compiler_initialize();

        for (VkFormat format : {VK_FORMAT_D32_SFLOAT, VK_FORMAT_X8_D24_UNORM_PACK32}) {
            VkFormatProperties properties;
            m_f->vkGetPhysicalDeviceFormatProperties(m_physical, format, &properties);
            if (properties.optimalTilingFeatures & VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT) {
                m_depthFormat = format;
                break;
            }
        }
        VkFormatProperties normals;
        m_f->vkGetPhysicalDeviceFormatProperties(m_physical, VK_FORMAT_A2B10G10R10_SNORM_PACK32, &normals);
        if (!(normals.bufferFeatures & VK_FORMAT_FEATURE_VERTEX_BUFFER_BIT))
            qWarning("GltfMascot: this GPU can't read packed normals as vertex input; lighting will be wrong");

        createRenderPass();
        createLayouts();
        m_frameStride = align(sizeof(FrameBlock), m_properties.limits.minUniformBufferOffsetAlignment);
        m_frameUniforms = createBuffer(m_frameStride * VkDeviceSize(m_framesInFlight), VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT, true);
        m_framePool = createPool(1, 0);
        m_frameSet = allocateSet(m_framePool, m_setLayouts[0]);
        writeBuffer(m_frameSet, m_frameUniforms, sizeof(FrameBlock));
        m_zeroBuffer = createBuffer(8, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT, true);
        std::memset(m_zeroBuffer.mapped, 0, 8);
        QImage white(1, 1, QImage::Format_RGBA8888);
        white.fill(Qt::white);
        m_white = createTexture(cb, white, 0x812F, 0x812F);
    }

    void createRenderPass()
    {
        VkAttachmentDescription attachments[3] = {};
        attachments[0].format = colorFormat;
        attachments[0].samples = samples;
        attachments[0].loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR;
        attachments[0].storeOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
        attachments[0].stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        attachments[0].stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
        attachments[0].initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        attachments[0].finalLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        attachments[1] = attachments[0];
        attachments[1].format = m_depthFormat;
        attachments[1].finalLayout = VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL;
        attachments[2] = attachments[0];
        attachments[2].samples = VK_SAMPLE_COUNT_1_BIT;
        attachments[2].loadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        attachments[2].storeOp = VK_ATTACHMENT_STORE_OP_STORE;
        attachments[2].finalLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
        const VkAttachmentReference color{0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
        const VkAttachmentReference depth{1, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL};
        const VkAttachmentReference resolve{2, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
        VkSubpassDescription subpass{};
        subpass.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS;
        subpass.colorAttachmentCount = 1;
        subpass.pColorAttachments = &color;
        subpass.pResolveAttachments = &resolve;
        subpass.pDepthStencilAttachment = &depth;
        VkSubpassDependency dependencies[2] = {};
        dependencies[0].srcSubpass = VK_SUBPASS_EXTERNAL;
        dependencies[0].dstSubpass = 0;
        dependencies[0].srcStageMask = VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT | VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT
            | VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT;
        dependencies[0].dstStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT;
        dependencies[0].srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT;
        dependencies[0].dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT;
        dependencies[1].srcSubpass = 0;
        dependencies[1].dstSubpass = VK_SUBPASS_EXTERNAL;
        dependencies[1].srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        dependencies[1].dstStageMask = VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;
        dependencies[1].srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
        dependencies[1].dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
        VkRenderPassCreateInfo info{VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};
        info.attachmentCount = 3;
        info.pAttachments = attachments;
        info.subpassCount = 1;
        info.pSubpasses = &subpass;
        info.dependencyCount = 2;
        info.pDependencies = dependencies;
        m_df->vkCreateRenderPass(m_device, &info, nullptr, &m_renderPass);
    }

    void createLayouts()
    {
        const auto setLayout = [this](std::initializer_list<VkDescriptorSetLayoutBinding> bindings) {
            VkDescriptorSetLayoutCreateInfo info{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
            info.bindingCount = uint32_t(bindings.size());
            info.pBindings = bindings.begin();
            VkDescriptorSetLayout layout = VK_NULL_HANDLE;
            m_df->vkCreateDescriptorSetLayout(m_device, &info, nullptr, &layout);
            return layout;
        };
        m_setLayouts[0] = setLayout({{0, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, 1, pushStages, nullptr}});
        m_setLayouts[1] = setLayout({{0, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, 1, VK_SHADER_STAGE_VERTEX_BIT, nullptr}});
        m_setLayouts[2] = setLayout({{0, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 1, VK_SHADER_STAGE_FRAGMENT_BIT, nullptr},
                                     {1, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 1, VK_SHADER_STAGE_FRAGMENT_BIT, nullptr}});
        const VkPushConstantRange push{pushStages, 0, sizeof(MaterialPush)};
        VkPipelineLayoutCreateInfo info{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
        info.setLayoutCount = 3;
        info.pSetLayouts = m_setLayouts;
        info.pushConstantRangeCount = 1;
        info.pPushConstantRanges = &push;
        m_df->vkCreatePipelineLayout(m_device, &info, nullptr, &m_pipelineLayout);
    }

    uint32_t memoryType(uint32_t bits, VkMemoryPropertyFlags flags) const
    {
        for (uint32_t i = 0; i < m_memoryProperties.memoryTypeCount; ++i) {
            if ((bits & (1u << i)) && (m_memoryProperties.memoryTypes[i].propertyFlags & flags) == flags)
                return i;
        }
        return 0;
    }

    VkDeviceMemory allocate(const VkMemoryRequirements &requirements, VkMemoryPropertyFlags flags)
    {
        VkMemoryAllocateInfo info{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
        info.allocationSize = requirements.size;
        info.memoryTypeIndex = memoryType(requirements.memoryTypeBits, flags);
        VkDeviceMemory memory = VK_NULL_HANDLE;
        if (m_df->vkAllocateMemory(m_device, &info, nullptr, &memory) != VK_SUCCESS)
            qWarning("GltfMascot: failed to allocate %llu bytes of GPU memory", static_cast<unsigned long long>(requirements.size));
        return memory;
    }

    Buffer createBuffer(VkDeviceSize size, VkBufferUsageFlags usage, bool host)
    {
        Buffer b;
        VkBufferCreateInfo info{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
        info.size = std::max<VkDeviceSize>(size, 4);
        info.usage = usage;
        info.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
        m_df->vkCreateBuffer(m_device, &info, nullptr, &b.buffer);
        VkMemoryRequirements requirements;
        m_df->vkGetBufferMemoryRequirements(m_device, b.buffer, &requirements);
        b.memory = allocate(requirements, host ? VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
                                               : VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        m_df->vkBindBufferMemory(m_device, b.buffer, b.memory, 0);
        if (host)
            m_df->vkMapMemory(m_device, b.memory, 0, VK_WHOLE_SIZE, 0, &b.mapped);
        return b;
    }

    Buffer deviceBuffer(VkCommandBuffer cb, const std::vector<uint8_t> &data, VkBufferUsageFlags usage)
    {
        Buffer staging = createBuffer(data.size(), VK_BUFFER_USAGE_TRANSFER_SRC_BIT, true);
        std::memcpy(staging.mapped, data.data(), data.size());
        Buffer b = createBuffer(data.size(), usage | VK_BUFFER_USAGE_TRANSFER_DST_BIT, false);
        const VkBufferCopy region{0, 0, data.size()};
        m_df->vkCmdCopyBuffer(cb, staging.buffer, b.buffer, 1, &region);
        release(staging);
        return b;
    }

    Image createImage(const QSize &size, VkFormat format, uint32_t levels, VkSampleCountFlagBits sampleCount,
                      VkImageUsageFlags usage, VkImageAspectFlags aspect)
    {
        Image image;
        VkImageCreateInfo info{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
        info.imageType = VK_IMAGE_TYPE_2D;
        info.format = format;
        info.extent = {uint32_t(size.width()), uint32_t(size.height()), 1};
        info.mipLevels = levels;
        info.arrayLayers = 1;
        info.samples = sampleCount;
        info.tiling = VK_IMAGE_TILING_OPTIMAL;
        info.usage = usage;
        info.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        m_df->vkCreateImage(m_device, &info, nullptr, &image.image);
        VkMemoryRequirements requirements;
        m_df->vkGetImageMemoryRequirements(m_device, image.image, &requirements);
        image.memory = allocate(requirements, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        m_df->vkBindImageMemory(m_device, image.image, image.memory, 0);
        VkImageViewCreateInfo view{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
        view.image = image.image;
        view.viewType = VK_IMAGE_VIEW_TYPE_2D;
        view.format = format;
        view.subresourceRange = {aspect, 0, levels, 0, 1};
        m_df->vkCreateImageView(m_device, &view, nullptr, &image.view);
        return image;
    }

    void barrier(VkCommandBuffer cb, VkImage image, uint32_t level, uint32_t levels, VkImageLayout from, VkImageLayout to,
                 VkAccessFlags srcAccess, VkAccessFlags dstAccess, VkPipelineStageFlags srcStage, VkPipelineStageFlags dstStage)
    {
        VkImageMemoryBarrier b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
        b.srcAccessMask = srcAccess;
        b.dstAccessMask = dstAccess;
        b.oldLayout = from;
        b.newLayout = to;
        b.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        b.image = image;
        b.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, level, levels, 0, 1};
        m_df->vkCmdPipelineBarrier(cb, srcStage, dstStage, 0, 0, nullptr, 0, nullptr, 1, &b);
    }

    Image createTexture(VkCommandBuffer cb, const QImage &source, int wrapS, int wrapT)
    {
        const QImage pixels = source.convertToFormat(QImage::Format_RGBA8888);
        const uint32_t levels = uint32_t(std::floor(std::log2(std::max(pixels.width(), pixels.height())))) + 1;
        Image image = createImage(pixels.size(), colorFormat, levels, VK_SAMPLE_COUNT_1_BIT,
                                  VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
                                  VK_IMAGE_ASPECT_COLOR_BIT);
        const auto bytes = VkDeviceSize(pixels.sizeInBytes());
        Buffer staging = createBuffer(bytes, VK_BUFFER_USAGE_TRANSFER_SRC_BIT, true);
        std::memcpy(staging.mapped, pixels.constBits(), bytes);
        barrier(cb, image.image, 0, levels, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 0,
                VK_ACCESS_TRANSFER_WRITE_BIT, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT);
        VkBufferImageCopy copy{};
        copy.bufferRowLength = uint32_t(pixels.bytesPerLine() / 4);
        copy.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
        copy.imageExtent = {uint32_t(pixels.width()), uint32_t(pixels.height()), 1};
        m_df->vkCmdCopyBufferToImage(cb, staging.buffer, image.image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &copy);
        int32_t width = pixels.width(), height = pixels.height();
        for (uint32_t level = 1; level < levels; ++level) {
            barrier(cb, image.image, level - 1, 1, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                    VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_TRANSFER_READ_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                    VK_PIPELINE_STAGE_TRANSFER_BIT);
            VkImageBlit blit{};
            blit.srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, level - 1, 0, 1};
            blit.srcOffsets[1] = {width, height, 1};
            width = std::max(1, width / 2);
            height = std::max(1, height / 2);
            blit.dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, level, 0, 1};
            blit.dstOffsets[1] = {width, height, 1};
            m_df->vkCmdBlitImage(cb, image.image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, image.image,
                                 VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &blit, VK_FILTER_LINEAR);
        }
        if (levels > 1)
            barrier(cb, image.image, 0, levels - 1, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                    VK_ACCESS_TRANSFER_READ_BIT, VK_ACCESS_SHADER_READ_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                    VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
        barrier(cb, image.image, levels - 1, 1, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_SHADER_READ_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
        release(staging);

        VkSamplerCreateInfo sampler{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
        sampler.magFilter = VK_FILTER_LINEAR;
        sampler.minFilter = VK_FILTER_LINEAR;
        sampler.mipmapMode = VK_SAMPLER_MIPMAP_MODE_LINEAR;
        sampler.addressModeU = addressMode(wrapS);
        sampler.addressModeV = addressMode(wrapT);
        sampler.addressModeW = VK_SAMPLER_ADDRESS_MODE_REPEAT;
        sampler.maxLod = float(levels);
        m_df->vkCreateSampler(m_device, &sampler, nullptr, &image.sampler);
        return image;
    }

    VkDescriptorPool createPool(uint32_t buffers, uint32_t textures)
    {
        VkDescriptorPoolSize sizes[2];
        uint32_t count = 0;
        if (buffers)
            sizes[count++] = {VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, buffers};
        if (textures)
            sizes[count++] = {VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, textures};
        VkDescriptorPoolCreateInfo info{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
        info.maxSets = buffers + textures / 2;
        info.poolSizeCount = count;
        info.pPoolSizes = sizes;
        VkDescriptorPool pool = VK_NULL_HANDLE;
        m_df->vkCreateDescriptorPool(m_device, &info, nullptr, &pool);
        return pool;
    }

    VkDescriptorSet allocateSet(VkDescriptorPool pool, VkDescriptorSetLayout layout)
    {
        VkDescriptorSetAllocateInfo info{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
        info.descriptorPool = pool;
        info.descriptorSetCount = 1;
        info.pSetLayouts = &layout;
        VkDescriptorSet set = VK_NULL_HANDLE;
        m_df->vkAllocateDescriptorSets(m_device, &info, &set);
        return set;
    }

    void writeBuffer(VkDescriptorSet set, const Buffer &buffer, VkDeviceSize range)
    {
        const VkDescriptorBufferInfo info{buffer.buffer, 0, range};
        VkWriteDescriptorSet write{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
        write.dstSet = set;
        write.descriptorCount = 1;
        write.descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC;
        write.pBufferInfo = &info;
        m_df->vkUpdateDescriptorSets(m_device, 1, &write, 0, nullptr);
    }

    void writeTextures(VkDescriptorSet set, const Image &base, const Image &emissive)
    {
        const VkDescriptorImageInfo infos[2] = {{base.sampler, base.view, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL},
                                                {emissive.sampler, emissive.view, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL}};
        VkWriteDescriptorSet write{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
        write.dstSet = set;
        write.descriptorCount = 2;
        write.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        write.pImageInfo = infos;
        m_df->vkUpdateDescriptorSets(m_device, 1, &write, 0, nullptr);
    }

    void upload(VkCommandBuffer cb)
    {
        releaseGeometry();
        m_dirty = false;
        if (!m_model || !m_geometry)
            return;
        m_maxJoints = std::clamp(std::max(m_model->maxJoints, 256), 1, int(m_properties.limits.maxUniformBufferRange / 64));
        m_shadersDirty = true;

        for (const mascot::Texture &t : m_geometry->textures)
            m_textures.push_back(createTexture(cb, t.image, t.wrapS, t.wrapT));
        for (const auto &mesh : m_geometry->meshes) {
            auto &gpuMesh = m_meshes.emplace_back();
            for (const mascot::Primitive &prim : mesh) {
                GpuPrimitive gpu;
                gpu.vertices = deviceBuffer(cb, prim.vertices, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
                gpu.indices = deviceBuffer(cb, prim.indices, VK_BUFFER_USAGE_INDEX_BUFFER_BIT);
                gpu.count = uint32_t(prim.indexCount);
                gpu.indexType = prim.wideIndices ? VK_INDEX_TYPE_UINT32 : VK_INDEX_TYPE_UINT16;
                gpu.layout = prim.skinned ? (prim.wideJoints ? 2 : 1) : 0;
                gpu.material = prim.material;
                gpuMesh.push_back(gpu);
            }
        }
        VkMemoryBarrier copied{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
        copied.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        copied.dstAccessMask = VK_ACCESS_VERTEX_ATTRIBUTE_READ_BIT | VK_ACCESS_INDEX_READ_BIT;
        m_df->vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_VERTEX_INPUT_BIT, 0, 1, &copied, 0, nullptr,
                                   0, nullptr);

        const VkDeviceSize blockSize = VkDeviceSize(m_maxJoints) * 64;
        m_jointStride = align(blockSize, m_properties.limits.minUniformBufferOffsetAlignment);
        for (size_t i = 0; i < m_model->skins.size(); ++i)
            m_skinBuffers.push_back(createBuffer(m_jointStride * VkDeviceSize(m_framesInFlight), VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT, true));
        m_skinBuffers.push_back(createBuffer(m_jointStride, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT, true));
        std::memset(m_skinBuffers.back().mapped, 0, m_jointStride);

        const uint32_t materials = uint32_t(m_model->materials.size()) + 1;
        m_pool = createPool(uint32_t(m_skinBuffers.size()), materials * 2);
        for (const Buffer &b : m_skinBuffers) {
            m_skinSets.push_back(allocateSet(m_pool, m_setLayouts[1]));
            writeBuffer(m_skinSets.back(), b, blockSize);
        }
        const auto texture = [this](int index) -> const Image & {
            return index >= 0 && size_t(index) < m_textures.size() ? m_textures[size_t(index)] : m_white;
        };
        std::vector<mascot::Material> all = m_model->materials;
        all.emplace_back();
        for (const mascot::Material &mat : all) {
            m_materialSets.push_back(allocateSet(m_pool, m_setLayouts[2]));
            writeTextures(m_materialSets.back(), texture(mat.texture), texture(mat.emissiveTexture));
        }
        m_geometry.reset();
    }

    VkShaderModule compile(const QByteArray &source, shaderc_shader_kind kind, const char *label)
    {
        shaderc_compile_options_t options = shaderc_compile_options_initialize();
        shaderc_compile_options_set_target_env(options, shaderc_target_env_vulkan, shaderc_env_version_vulkan_1_0);
        shaderc_compilation_result_t result
            = shaderc_compile_into_spv(m_compiler, source.constData(), size_t(source.size()), kind, label, "main", options);
        shaderc_compile_options_release(options);
        VkShaderModule module = VK_NULL_HANDLE;
        if (shaderc_result_get_compilation_status(result) == shaderc_compilation_status_success) {
            VkShaderModuleCreateInfo info{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
            info.codeSize = shaderc_result_get_length(result);
            info.pCode = reinterpret_cast<const uint32_t *>(shaderc_result_get_bytes(result));
            m_df->vkCreateShaderModule(m_device, &info, nullptr, &module);
        } else {
            qWarning("GltfMascot: %s shader failed to compile:\n%s", label, shaderc_result_get_error_message(result));
        }
        shaderc_result_release(result);
        return module;
    }

    void compilePrograms()
    {
        releasePrograms();
        m_shadersDirty = false;
        const QByteArray header = "#version 450\n#define MAX_JOINTS " + QByteArray::number(m_maxJoints)
            + "\n#define MAX_LIGHTS " + QByteArray::number(maxLights) + "\n";
        const QByteArray material = header + builtinShader("vulkan.glsl");
        m_materialVertex = compile(material + builtinShader("skin.vert"), shaderc_vertex_shader, "skinning");
        const QByteArray prelude = material + builtinShader("material.glsl");
        if (!m_shaders.material.isEmpty())
            m_materialFragment = compile(prelude + "#line 1\n" + m_shaders.material, shaderc_fragment_shader, "custom material");
        if (!m_materialFragment)
            m_materialFragment = compile(prelude + builtinShader("material.frag"), shaderc_fragment_shader, "built-in material");

        const QByteArray effect = header + "#define EFFECT 1\n" + builtinShader("vulkan.glsl");
        m_effectVertex = compile(effect + builtinShader("billboard.vert"), shaderc_vertex_shader, "billboard");
        const QByteArray effectPrelude = effect + builtinShader("effect.glsl");
        for (const QByteArray &source : m_shaders.effects) {
            const VkShaderModule fragment
                = source.isEmpty() ? VK_NULL_HANDLE : compile(effectPrelude + "#line 1\n" + source, shaderc_fragment_shader, "effect");
            m_effectPipelines.push_back(fragment && m_effectVertex ? createPipeline(m_effectVertex, fragment, -1, true, 0) : VK_NULL_HANDLE);
            m_df->vkDestroyShaderModule(m_device, fragment, nullptr);
        }
    }

    VkPipeline createPipeline(VkShaderModule vertex, VkShaderModule fragment, int layout, bool blend, int cull)
    {
        const VkPipelineShaderStageCreateInfo stages[2] = {
            {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0, VK_SHADER_STAGE_VERTEX_BIT, vertex, "main", nullptr},
            {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0, VK_SHADER_STAGE_FRAGMENT_BIT, fragment, "main", nullptr},
        };
        const uint32_t strides[3] = {24, 32, 36};
        const VkVertexInputBindingDescription bindings[2] = {
            {0, layout >= 0 ? strides[layout] : 0, VK_VERTEX_INPUT_RATE_VERTEX},
            {1, 0, VK_VERTEX_INPUT_RATE_VERTEX},
        };
        const VkVertexInputAttributeDescription attributes[5] = {
            {0, 0, VK_FORMAT_R32G32B32_SFLOAT, 0},
            {1, 0, VK_FORMAT_A2B10G10R10_SNORM_PACK32, 12},
            {2, 0, VK_FORMAT_R32G32_SFLOAT, 16},
            layout == 0   ? VkVertexInputAttributeDescription{3, 1, VK_FORMAT_R8G8B8A8_UINT, 0}
                : layout == 1 ? VkVertexInputAttributeDescription{3, 0, VK_FORMAT_R8G8B8A8_UINT, 24}
                              : VkVertexInputAttributeDescription{3, 0, VK_FORMAT_R16G16B16A16_UINT, 24},
            layout == 0 ? VkVertexInputAttributeDescription{4, 1, VK_FORMAT_R8G8B8A8_UNORM, 4}
                        : VkVertexInputAttributeDescription{4, 0, VK_FORMAT_R8G8B8A8_UNORM, layout == 1 ? 28u : 32u},
        };
        VkPipelineVertexInputStateCreateInfo input{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
        if (layout >= 0) {
            input.vertexBindingDescriptionCount = layout == 0 ? 2 : 1;
            input.pVertexBindingDescriptions = bindings;
            input.vertexAttributeDescriptionCount = 5;
            input.pVertexAttributeDescriptions = attributes;
        }
        VkPipelineInputAssemblyStateCreateInfo assembly{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
        assembly.topology = layout >= 0 ? VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST : VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP;
        VkPipelineViewportStateCreateInfo viewport{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
        viewport.viewportCount = 1;
        viewport.scissorCount = 1;
        VkPipelineRasterizationStateCreateInfo raster{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
        raster.polygonMode = VK_POLYGON_MODE_FILL;
        raster.cullMode = cull ? VK_CULL_MODE_BACK_BIT : VK_CULL_MODE_NONE;
        raster.frontFace = cull == 2 ? VK_FRONT_FACE_CLOCKWISE : VK_FRONT_FACE_COUNTER_CLOCKWISE;
        raster.lineWidth = 1;
        VkPipelineMultisampleStateCreateInfo multisample{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
        multisample.rasterizationSamples = samples;
        VkPipelineDepthStencilStateCreateInfo depth{VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
        depth.depthTestEnable = VK_TRUE;
        depth.depthWriteEnable = blend ? VK_FALSE : VK_TRUE;
        depth.depthCompareOp = VK_COMPARE_OP_LESS_OR_EQUAL;
        VkPipelineColorBlendAttachmentState attachment{};
        attachment.blendEnable = blend;
        attachment.srcColorBlendFactor = VK_BLEND_FACTOR_ONE;
        attachment.dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        attachment.colorBlendOp = VK_BLEND_OP_ADD;
        attachment.srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE;
        attachment.dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        attachment.alphaBlendOp = VK_BLEND_OP_ADD;
        attachment.colorWriteMask = VK_COLOR_COMPONENT_R_BIT | VK_COLOR_COMPONENT_G_BIT | VK_COLOR_COMPONENT_B_BIT
            | VK_COLOR_COMPONENT_A_BIT;
        VkPipelineColorBlendStateCreateInfo colorBlend{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
        colorBlend.attachmentCount = 1;
        colorBlend.pAttachments = &attachment;
        const VkDynamicState dynamics[2] = {VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR};
        VkPipelineDynamicStateCreateInfo dynamic{VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO};
        dynamic.dynamicStateCount = 2;
        dynamic.pDynamicStates = dynamics;
        VkGraphicsPipelineCreateInfo info{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};
        info.stageCount = 2;
        info.pStages = stages;
        info.pVertexInputState = &input;
        info.pInputAssemblyState = &assembly;
        info.pViewportState = &viewport;
        info.pRasterizationState = &raster;
        info.pMultisampleState = &multisample;
        info.pDepthStencilState = &depth;
        info.pColorBlendState = &colorBlend;
        info.pDynamicState = &dynamic;
        info.layout = m_pipelineLayout;
        info.renderPass = m_renderPass;
        VkPipeline pipeline = VK_NULL_HANDLE;
        if (m_df->vkCreateGraphicsPipelines(m_device, VK_NULL_HANDLE, 1, &info, nullptr, &pipeline) != VK_SUCCESS)
            qWarning("GltfMascot: failed to create a Vulkan pipeline");
        return pipeline;
    }

    VkPipeline materialPipeline(int layout, bool blend, int cull)
    {
        VkPipeline &pipeline = m_materialPipelines[size_t((layout * 2 + int(blend)) * 3 + cull)];
        if (!pipeline && m_materialVertex && m_materialFragment)
            pipeline = createPipeline(m_materialVertex, m_materialFragment, layout, blend, cull);
        return pipeline;
    }

    void ensureTargets()
    {
        if (m_framebuffer && m_targetSize == m_size)
            return;
        releaseTargets();
        m_targetSize = m_size;
        m_msColor = createImage(m_size, colorFormat, 1, samples,
                                VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
        m_msDepth = createImage(m_size, m_depthFormat, 1, samples,
                                VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT,
                                VK_IMAGE_ASPECT_DEPTH_BIT);
        m_resolve = createImage(m_size, colorFormat, 1, VK_SAMPLE_COUNT_1_BIT,
                                VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_SAMPLED_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
        const VkImageView views[3] = {m_msColor.view, m_msDepth.view, m_resolve.view};
        VkFramebufferCreateInfo info{VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};
        info.renderPass = m_renderPass;
        info.attachmentCount = 3;
        info.pAttachments = views;
        info.width = uint32_t(m_size.width());
        info.height = uint32_t(m_size.height());
        info.layers = 1;
        m_df->vkCreateFramebuffer(m_device, &info, nullptr, &m_framebuffer);
        std::unique_ptr<QSGTexture> texture(QNativeInterface::QSGVulkanTexture::fromNative(
            m_resolve.image, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, m_window, m_size, QQuickWindow::TextureHasAlphaChannel));
        setTexture(texture.get());
        m_texture = std::move(texture);
    }

    void render(VkCommandBuffer cb)
    {
        static const mascot::Rig noRig;
        const auto slot = VkDeviceSize(m_window->graphicsStateInfo().currentFrameSlot);
        std::optional<mascot::Frame> frame;
        if (m_model && !m_skinSets.empty() && m_materialVertex && m_materialFragment)
            frame = mascot::frame(*m_model, m_rig ? *m_rig : noRig, m_settings, m_time, m_size);
        if (frame)
            writeUniforms(*frame, slot);

        VkClearValue clears[2] = {};
        clears[1].depthStencil = {1, 0};
        VkRenderPassBeginInfo begin{VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};
        begin.renderPass = m_renderPass;
        begin.framebuffer = m_framebuffer;
        begin.renderArea.extent = {uint32_t(m_targetSize.width()), uint32_t(m_targetSize.height())};
        begin.clearValueCount = 2;
        begin.pClearValues = clears;
        m_df->vkCmdBeginRenderPass(cb, &begin, VK_SUBPASS_CONTENTS_INLINE);
        if (frame)
            draw(cb, *frame, slot);
        m_df->vkCmdEndRenderPass(cb);
    }

    void writeUniforms(const mascot::Frame &frame, VkDeviceSize slot)
    {
        static const QMatrix4x4 clip(1, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0.5f, 0.5f, 0, 0, 0, 1);
        FrameBlock block{};
        const QMatrix4x4 viewProjection = clip * frame.viewProjection;
        std::copy(viewProjection.constData(), viewProjection.constData() + 16, block.viewProjection);
        const QVector3D ambient = rgb(m_settings.ambient);
        const QVector3D key = rgb(m_settings.key);
        const float light[3] = {0.36f, 0.8f, 0.48f};
        std::copy(light, light + 3, block.light);
        block.time = frame.seconds;
        block.ambient[0] = ambient.x();
        block.ambient[1] = ambient.y();
        block.ambient[2] = ambient.z();
        block.lightCount = frame.lightCount;
        block.lightColor[0] = key.x();
        block.lightColor[1] = key.y();
        block.lightColor[2] = key.z();
        for (int i = 0; i < frame.lightCount; ++i) {
            std::copy(frame.lights[i], frame.lights[i] + 4, block.lights[i]);
            std::copy(frame.lightColors[i], frame.lightColors[i] + 3, block.lightColors[i]);
        }
        std::memcpy(static_cast<char *>(m_frameUniforms.mapped) + slot * m_frameStride, &block, sizeof block);
        for (size_t i = 0; i < m_model->skins.size() && i + 1 < m_skinBuffers.size(); ++i)
            frame.palette(m_model->skins[i], size_t(m_maxJoints),
                          reinterpret_cast<float *>(static_cast<char *>(m_skinBuffers[i].mapped) + slot * m_jointStride));
    }

    void draw(VkCommandBuffer cb, const mascot::Frame &frame, VkDeviceSize slot)
    {
        const VkViewport viewport{0, 0, float(m_targetSize.width()), float(m_targetSize.height()), 0, 1};
        const VkRect2D scissor{{0, 0}, {uint32_t(m_targetSize.width()), uint32_t(m_targetSize.height())}};
        m_df->vkCmdSetViewport(cb, 0, 1, &viewport);
        m_df->vkCmdSetScissor(cb, 0, 1, &scissor);
        const auto frameOffset = uint32_t(slot * m_frameStride);
        m_df->vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, m_pipelineLayout, 0, 1, &m_frameSet, 1, &frameOffset);

        const mascot::Settings &s = m_settings;
        const mascot::Model &model = *m_model;
        const mascot::Material fallback;
        const size_t skins = m_skinSets.size() - 1;
        VkPipeline bound = VK_NULL_HANDLE;
        for (int pass = 0; pass < 2; ++pass) {
            for (size_t n = 0; n < model.nodes.size(); ++n) {
                const mascot::Node &node = model.nodes[n];
                if (node.mesh < 0 || size_t(node.mesh) >= m_meshes.size())
                    continue;
                for (const GpuPrimitive &prim : m_meshes[size_t(node.mesh)]) {
                    const bool hasMaterial = prim.material >= 0 && size_t(prim.material) < model.materials.size();
                    const mascot::Material &mat = hasMaterial ? model.materials[size_t(prim.material)] : fallback;
                    if (mat.blend != (pass == 1))
                        continue;
                    const bool skinned = prim.layout && node.skin >= 0 && size_t(node.skin) < skins;
                    const QMatrix4x4 transform = skinned ? frame.scene : frame.scene * frame.world[n];
                    const int cull = mat.doubleSided ? 0 : (!skinned && transform.determinant() < 0 ? 2 : 1);
                    const VkPipeline pipeline = materialPipeline(prim.layout, pass == 1, cull);
                    if (!pipeline)
                        continue;
                    if (pipeline != bound) {
                        m_df->vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline);
                        bound = pipeline;
                    }
                    const VkDescriptorSet sets[2] = {m_skinSets[skinned ? size_t(node.skin) : skins],
                                                     m_materialSets[hasMaterial ? size_t(prim.material) : m_materialSets.size() - 1]};
                    const uint32_t jointOffset = skinned ? uint32_t(slot * m_jointStride) : 0;
                    m_df->vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, m_pipelineLayout, 1, 2, sets, 1, &jointOffset);
                    MaterialPush push{};
                    std::copy(transform.constData(), transform.constData() + 16, push.model);
                    push.color[0] = mat.color.x();
                    push.color[1] = mat.color.y();
                    push.color[2] = mat.color.z();
                    push.color[3] = mat.color.w();
                    push.emissive[0] = mat.emissive.x();
                    push.emissive[1] = mat.emissive.y();
                    push.emissive[2] = mat.emissive.z();
                    push.cutoff = mat.cutoff;
                    push.alphaMode = mat.blend ? 2 : (mat.cutoff >= 0 ? 1 : 0);
                    push.skinned = skinned;
                    push.textured = mat.texture >= 0 && size_t(mat.texture) < m_textures.size();
                    push.emissiveTextured = mat.emissiveTexture >= 0 && size_t(mat.emissiveTexture) < m_textures.size();
                    push.unlit = s.unlit || mat.unlit;
                    m_df->vkCmdPushConstants(cb, m_pipelineLayout, pushStages, 0, sizeof push, &push);
                    const VkBuffer buffers[2] = {prim.vertices.buffer, m_zeroBuffer.buffer};
                    const VkDeviceSize offsets[2] = {0, 0};
                    m_df->vkCmdBindVertexBuffers(cb, 0, prim.layout ? 1 : 2, buffers, offsets);
                    m_df->vkCmdBindIndexBuffer(cb, prim.indices.buffer, 0, prim.indexType);
                    m_df->vkCmdDrawIndexed(cb, prim.count, 1, 0, 0, 0);
                }
            }
        }

        for (const auto &[i, center] : frame.effects) {
            if (i >= m_effectPipelines.size() || !m_effectPipelines[i])
                continue;
            const mascot::Effect &effect = s.effects[i];
            const QVector3D color = rgb(effect.color);
            const EffectPush push{{center.x(), center.y(), center.z()}, 0, {color.x(), color.y(), color.z()}, 0,
                                  {float(effect.width) * 0.5f, float(effect.height)}};
            m_df->vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, m_effectPipelines[i]);
            m_df->vkCmdPushConstants(cb, m_pipelineLayout, pushStages, 0, sizeof push, &push);
            m_df->vkCmdDraw(cb, 4, 1, 0, 0);
        }
    }

    void defer(std::function<void()> release)
    {
        m_releases.emplace_back(m_frame + quint64(m_framesInFlight), std::move(release));
    }

    void collect(bool all)
    {
        for (size_t i = 0; i < m_releases.size();) {
            if (all || m_releases[i].first <= m_frame) {
                m_releases[i].second();
                m_releases.erase(m_releases.begin() + ptrdiff_t(i));
            } else {
                ++i;
            }
        }
    }

    void release(Buffer &b)
    {
        defer([this, b] {
            m_df->vkDestroyBuffer(m_device, b.buffer, nullptr);
            m_df->vkFreeMemory(m_device, b.memory, nullptr);
        });
        b = {};
    }

    void release(Image &image)
    {
        defer([this, image] {
            m_df->vkDestroySampler(m_device, image.sampler, nullptr);
            m_df->vkDestroyImageView(m_device, image.view, nullptr);
            m_df->vkDestroyImage(m_device, image.image, nullptr);
            m_df->vkFreeMemory(m_device, image.memory, nullptr);
        });
        image = {};
    }

    void releaseGeometry()
    {
        for (auto &mesh : m_meshes) {
            for (GpuPrimitive &p : mesh) {
                release(p.vertices);
                release(p.indices);
            }
        }
        m_meshes.clear();
        for (Image &t : m_textures)
            release(t);
        m_textures.clear();
        for (Buffer &b : m_skinBuffers)
            release(b);
        m_skinBuffers.clear();
        m_skinSets.clear();
        m_materialSets.clear();
        const VkDescriptorPool pool = m_pool;
        defer([this, pool] { m_df->vkDestroyDescriptorPool(m_device, pool, nullptr); });
        m_pool = VK_NULL_HANDLE;
    }

    void releasePrograms()
    {
        for (VkShaderModule module : {m_materialVertex, m_materialFragment, m_effectVertex})
            m_df->vkDestroyShaderModule(m_device, module, nullptr);
        m_materialVertex = m_materialFragment = m_effectVertex = VK_NULL_HANDLE;
        std::vector<VkPipeline> pipelines(m_materialPipelines.begin(), m_materialPipelines.end());
        pipelines.insert(pipelines.end(), m_effectPipelines.begin(), m_effectPipelines.end());
        defer([this, pipelines] {
            for (VkPipeline pipeline : pipelines)
                m_df->vkDestroyPipeline(m_device, pipeline, nullptr);
        });
        m_materialPipelines.fill(VK_NULL_HANDLE);
        m_effectPipelines.clear();
    }

    void releaseTargets()
    {
        const VkFramebuffer framebuffer = m_framebuffer;
        defer([this, framebuffer] { m_df->vkDestroyFramebuffer(m_device, framebuffer, nullptr); });
        m_framebuffer = VK_NULL_HANDLE;
        release(m_msColor);
        release(m_msDepth);
        release(m_resolve);
    }

    QVulkanFunctions *m_f = nullptr;
    QVulkanDeviceFunctions *m_df = nullptr;
    VkPhysicalDevice m_physical = VK_NULL_HANDLE;
    VkDevice m_device = VK_NULL_HANDLE;
    VkQueue m_queue = VK_NULL_HANDLE;
    VkPhysicalDeviceProperties m_properties{};
    VkPhysicalDeviceMemoryProperties m_memoryProperties{};
    VkFormat m_depthFormat = VK_FORMAT_D32_SFLOAT;
    int m_framesInFlight = 2;
    quint64 m_frame = 0;
    std::vector<std::pair<quint64, std::function<void()>>> m_releases;
    shaderc_compiler_t m_compiler = nullptr;

    VkRenderPass m_renderPass = VK_NULL_HANDLE;
    VkDescriptorSetLayout m_setLayouts[3] = {};
    VkPipelineLayout m_pipelineLayout = VK_NULL_HANDLE;
    VkDescriptorPool m_framePool = VK_NULL_HANDLE;
    VkDescriptorSet m_frameSet = VK_NULL_HANDLE;
    Buffer m_frameUniforms;
    VkDeviceSize m_frameStride = 0;
    Buffer m_zeroBuffer;
    Image m_white;

    QSize m_targetSize;
    Image m_msColor;
    Image m_msDepth;
    Image m_resolve;
    VkFramebuffer m_framebuffer = VK_NULL_HANDLE;

    int m_maxJoints = 256;
    VkDeviceSize m_jointStride = 0;
    std::vector<std::vector<GpuPrimitive>> m_meshes;
    std::vector<Image> m_textures;
    std::vector<Buffer> m_skinBuffers;
    std::vector<VkDescriptorSet> m_skinSets;
    std::vector<VkDescriptorSet> m_materialSets;
    VkDescriptorPool m_pool = VK_NULL_HANDLE;

    VkShaderModule m_materialVertex = VK_NULL_HANDLE;
    VkShaderModule m_materialFragment = VK_NULL_HANDLE;
    VkShaderModule m_effectVertex = VK_NULL_HANDLE;
    std::array<VkPipeline, 18> m_materialPipelines{};
    std::vector<VkPipeline> m_effectPipelines;
};

MascotNode *createVulkanNode(QQuickWindow *window)
{
    return new VulkanNode(window);
}
