// RX 7900 XTX hardware ceilings: read-only VRAM bandwidth, D2D copy, FP16/BF16 GEMM, dispatch latency.
// Build: /opt/rocm/bin/hipcc -O3 --offload-arch=gfx1100 hw_ceilings.hip -lrocblas -o /tmp/hw_ceilings
// Prints one JSON object on stdout. Every metric is the median of timed reps after a warm-up.
#include <hip/hip_runtime.h>
#include <rocblas/rocblas.h>
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <vector>

#define CK(x) do { hipError_t e = (x); if (e != hipSuccess) { \
    fprintf(stderr, "HIP error %s at %s:%d\n", hipGetErrorString(e), __FILE__, __LINE__); exit(1); } } while (0)
#define RB(x) do { rocblas_status s = (x); if (s != rocblas_status_success) { \
    fprintf(stderr, "rocBLAS error %d at %s:%d\n", (int)s, __FILE__, __LINE__); exit(1); } } while (0)

static const size_t MiB = 1ull << 20;

// Read-only stream: float4 loads, one scalar write per block (keeps the loads alive).
__global__ void read_sum(const float4* __restrict__ p, size_t n4, float* out) {
    float acc = 0.f;
    for (size_t i = blockIdx.x * (size_t)blockDim.x + threadIdx.x; i < n4; i += (size_t)gridDim.x * blockDim.x) {
        float4 v = p[i];
        acc += v.x + v.y + v.z + v.w;
    }
    __shared__ float s[256];
    s[threadIdx.x] = acc;
    __syncthreads();
    for (int k = blockDim.x / 2; k > 0; k >>= 1) {
        if (threadIdx.x < k) s[threadIdx.x] += s[threadIdx.x + k];
        __syncthreads();
    }
    if (threadIdx.x == 0) out[blockIdx.x] = s[0];
}

__global__ void empty_kernel() {}

static float median(std::vector<float> v) {
    std::sort(v.begin(), v.end());
    return v[v.size() / 2];
}

template <typename F>
static float time_ms(F f, int warm, int reps, hipStream_t st) {
    hipEvent_t a, b;
    CK(hipEventCreate(&a)); CK(hipEventCreate(&b));
    for (int i = 0; i < warm; i++) f();
    CK(hipStreamSynchronize(st));
    std::vector<float> t;
    for (int i = 0; i < reps; i++) {
        CK(hipEventRecord(a, st)); f(); CK(hipEventRecord(b, st));
        CK(hipEventSynchronize(b));
        float ms; CK(hipEventElapsedTime(&ms, a, b)); t.push_back(ms);
    }
    CK(hipEventDestroy(a)); CK(hipEventDestroy(b));
    return median(t);
}

int main() {
    CK(hipSetDevice(0));
    hipDeviceProp_t prop; CK(hipGetDeviceProperties(&prop, 0));
    char bus[64]; CK(hipDeviceGetPCIBusId(bus, sizeof bus, 0));
    hipStream_t st; CK(hipStreamCreate(&st));
    const int blocks = prop.multiProcessorCount * 16;

    // 1) read-only bandwidth (GB/s = N / t, decimal GB)
    size_t big = 1024 * MiB;
    float4 *src, *dst; float* out;
    CK(hipMalloc(&src, big)); CK(hipMalloc(&dst, big)); CK(hipMalloc(&out, blocks * sizeof(float)));
    CK(hipMemset(src, 0, big)); CK(hipMemset(dst, 0, big));
    printf("{\"device\": \"%s\", \"hip_pci_bus_id\": \"%s\", \"metrics\": {", prop.name, bus);
    const size_t read_mib[] = {32, 512, 1024};
    for (size_t mib : read_mib) {
        size_t n = mib * MiB;
        float ms = time_ms([&] { read_sum<<<blocks, 256, 0, st>>>(src, n / 16, out); }, 3, 20, st);
        printf("\"read_only_gbs_%zum\": %.1f, ", mib, n / (ms * 1e-3) / 1e9);
    }
    // 2) D2D copy: bus traffic is read + write, so GB/s = 2N / t
    const size_t copy_mib[] = {512, 1024};
    for (size_t mib : copy_mib) {
        size_t n = mib * MiB;
        float ms = time_ms([&] { CK(hipMemcpyAsync(dst, src, n, hipMemcpyDeviceToDevice, st)); }, 3, 20, st);
        printf("\"d2d_bus_gbs_%zum\": %.1f, ", mib, 2.0 * n / (ms * 1e-3) / 1e9);
    }
    CK(hipFree(src)); CK(hipFree(dst)); CK(hipFree(out));

    // 3) square GEMM, f32 compute (prefill-only ceiling)
    rocblas_handle h; RB(rocblas_create_handle(&h)); RB(rocblas_set_stream(h, st));
    const struct { rocblas_datatype t; const char* name; } types[] = {
        {rocblas_datatype_f16_r, "fp16"}, {rocblas_datatype_bf16_r, "bf16"}};
    const int sizes[] = {4096, 8192};
    float alpha = 1.f, beta = 0.f;
    for (auto& ty : types) {
        for (int n : sizes) {
            size_t bytes = (size_t)n * n * 2;
            void *A, *B, *C;
            CK(hipMalloc(&A, bytes)); CK(hipMalloc(&B, bytes)); CK(hipMalloc(&C, bytes));
            CK(hipMemset(A, 0, bytes)); CK(hipMemset(B, 0, bytes));
            float ms = time_ms([&] {
                RB(rocblas_gemm_ex(h, rocblas_operation_none, rocblas_operation_none, n, n, n, &alpha,
                                   A, ty.t, n, B, ty.t, n, &beta, C, ty.t, n, C, ty.t, n,
                                   rocblas_datatype_f32_r, rocblas_gemm_algo_standard, 0, 0));
            }, 3, 15, st);
            printf("\"%s_tflops_%d\": %.1f, ", ty.name, n, 2.0 * n * n * n / (ms * 1e-3) / 1e12);
            CK(hipFree(A)); CK(hipFree(B)); CK(hipFree(C));
        }
    }
    RB(rocblas_destroy_handle(h));

    // 4) dispatch latency: 1,000 empty kernels, direct launches vs one HIP graph replay
    const int K = 1000;
    float direct = time_ms([&] { for (int i = 0; i < K; i++) empty_kernel<<<1, 64, 0, st>>>(); }, 2, 11, st);
    hipGraph_t g; hipGraphExec_t ge;
    CK(hipStreamBeginCapture(st, hipStreamCaptureModeGlobal));
    for (int i = 0; i < K; i++) empty_kernel<<<1, 64, 0, st>>>();
    CK(hipStreamEndCapture(st, &g));
    CK(hipGraphInstantiate(&ge, g, nullptr, nullptr, 0));
    float graph = time_ms([&] { CK(hipGraphLaunch(ge, st)); }, 2, 11, st);
    printf("\"direct_dispatch_us\": %.2f, \"graph_dispatch_us\": %.2f}}\n", direct * 1e3 / K, graph * 1e3 / K);
    CK(hipGraphExecDestroy(ge)); CK(hipGraphDestroy(g)); CK(hipStreamDestroy(st));
    return 0;
}
