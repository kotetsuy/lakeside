#include "../frame.hpp"
#include <vulkan/vulkan.hpp>
#include <fstream>
#include <stdexcept>
#include <vector>

struct Adapter {
    vk::PhysicalDevice gpu;
    uint32_t family;
};

Adapter selectAdapter(vk::Instance instance) {
    Adapter selected{};
    int best = -1;
    for (auto gpu : instance.enumeratePhysicalDevices()) {
        const auto props = gpu.getProperties();
        const auto families = gpu.getQueueFamilyProperties();
        // Prefer AMD, then other hardware, then software Vulkan.
        int score = props.vendorID == 0x1002 ? 2 :
                    props.deviceType == vk::PhysicalDeviceType::eCpu ? 0 : 1;
        for (uint32_t i = 0; i < families.size(); ++i) {
            if (score > best && (families[i].queueFlags & vk::QueueFlagBits::eCompute)) {
                selected = {gpu, i};
                best = score;
            }
        }
    }
    if (!selected.gpu) throw std::runtime_error("No Vulkan compute device available");
    return selected;
}

uint32_t hostMemory(vk::PhysicalDevice gpu, uint32_t allowed) {
    const auto props = gpu.getMemoryProperties();
    const auto required = vk::MemoryPropertyFlagBits::eHostVisible |
                          vk::MemoryPropertyFlagBits::eHostCoherent;
    uint32_t fallback = UINT32_MAX;
    for (uint32_t i = 0; i < props.memoryTypeCount; ++i) {
        const auto flags = props.memoryTypes[i].propertyFlags;
        if (!(allowed & (1u << i)) || (flags & required) != required) continue;
        if (flags & vk::MemoryPropertyFlagBits::eHostCached) return i;
        fallback = i;
    }
    if (fallback == UINT32_MAX) throw std::runtime_error("No coherent host memory for pixels");
    return fallback;
}

std::vector<uint32_t> readShader(const char* path) {
    std::ifstream file(path, std::ios::binary | std::ios::ate);
    const std::streamoff size = file.tellg();
    if (size <= 0 || size % 4) throw std::runtime_error("Missing or invalid SPIR-V shader");
    std::vector<uint32_t> code(size / 4);
    file.seekg(0);
    if (!file.read(reinterpret_cast<char*>(code.data()), size))
        throw std::runtime_error("Failed to read SPIR-V shader");
    return code;
}

int main(int argc, const char* argv[]) try {
    Frame frame{};
    unsigned fps{}, count{};
    if (!parseArgs(argc, argv, frame, fps, count)) return 1;
    static_assert(sizeof(Frame) == 16);
    const auto code = readShader(argv[1]);
    auto instance = vk::createInstanceUnique(vk::InstanceCreateInfo{});
    const auto [gpu, family] = selectAdapter(*instance);
    std::fprintf(stderr, "Vulkan device: %s\n", gpu.getProperties().deviceName.data());

    const float priority = 1.0f;
    const vk::DeviceQueueCreateInfo queueInfo({}, family, 1, &priority);
    auto device = gpu.createDeviceUnique(vk::DeviceCreateInfo({}, queueInfo));
    auto queue = device->getQueue(family, 0);

    const size_t bytes = size_t(frame.width) * frame.height * 4;
    vk::UniqueDeviceMemory memory; // Outlive the bound buffer.
    auto buffer = device->createBufferUnique({{}, bytes, vk::BufferUsageFlagBits::eStorageBuffer});
    const auto req = device->getBufferMemoryRequirements(*buffer);
    memory = device->allocateMemoryUnique({req.size, hostMemory(gpu, req.memoryTypeBits)});
    device->bindBufferMemory(*buffer, *memory, 0);
    const void* pixels = device->mapMemory(*memory, 0, bytes);

    constexpr auto storage = vk::DescriptorType::eStorageBuffer;
    constexpr auto compute = vk::ShaderStageFlagBits::eCompute;
    const vk::DescriptorSetLayoutBinding binding(0, storage, 1, compute);
    auto setLayout = device->createDescriptorSetLayoutUnique({{}, binding});
    const vk::DescriptorPoolSize poolSize(storage, 1);
    auto pool = device->createDescriptorPoolUnique({{}, 1, poolSize});
    auto set = device->allocateDescriptorSets({*pool, *setLayout}).front();
    const vk::DescriptorBufferInfo output(*buffer, 0, bytes);
    device->updateDescriptorSets(vk::WriteDescriptorSet(set, 0, 0, 1, storage, nullptr, &output), {});

    const vk::PushConstantRange params(compute, 0, sizeof(Frame));
    auto layout = device->createPipelineLayoutUnique({{}, *setLayout, params});
    auto shader = device->createShaderModuleUnique({{}, code.size() * 4, code.data()});
    const vk::PipelineShaderStageCreateInfo stage({}, compute, *shader, "main");
    auto pipeline = device->createComputePipelineUnique({}, {{}, stage, *layout}).value;

    auto commands = device->createCommandPoolUnique({vk::CommandPoolCreateFlagBits::eResetCommandBuffer, family});
    auto cmd = device->allocateCommandBuffers({*commands, vk::CommandBufferLevel::ePrimary, 1}).front();
    const vk::MemoryBarrier readback(vk::AccessFlagBits::eShaderWrite, vk::AccessFlagBits::eHostRead);
    for (unsigned index = 0; index < count; ++index) {
        frame.time = float(index) / float(fps);
        cmd.begin(vk::CommandBufferBeginInfo(vk::CommandBufferUsageFlagBits::eOneTimeSubmit));
        cmd.bindPipeline(vk::PipelineBindPoint::eCompute, *pipeline);
        cmd.bindDescriptorSets(vk::PipelineBindPoint::eCompute, *layout, 0, set, {});
        cmd.pushConstants(*layout, compute, 0, sizeof(frame), &frame);
        cmd.dispatch((frame.width + 7) / 8, (frame.height + 7) / 8, 1);
        cmd.pipelineBarrier(vk::PipelineStageFlagBits::eComputeShader, vk::PipelineStageFlagBits::eHost,
                            {}, readback, {}, {});
        cmd.end();
        queue.submit(vk::SubmitInfo({}, {}, cmd));
        queue.waitIdle();
        if (std::fwrite(pixels, 1, bytes, stdout) != bytes) return 5;
    }
    device->unmapMemory(*memory);
    return std::fflush(stdout) == 0 ? 0 : 5;
} catch (const std::exception& error) {
    std::fprintf(stderr, "Vulkan: %s\n", error.what());
    return 2;
}
