// Fuzzes faasm's WAMR codegen, wasm::wamrCodegen (src/wamr/codegen.cpp), which the upload server
// and codegen_func run on user-uploaded function bytes when FAASM_WASM_VM=wamr. It follows that
// function step by step, with the same WAMR build options (mayhem/wamr/CMakeLists.txt) and LLVM 17:
//  - initialise WAMR once (WAMRWasmModule::initialiseWAMRGlobally: wasm_runtime_full_init);
//  - copy the bytes (WAMR may modify the buffer while loading);
//  - reject non-wasm input exactly as wamrCodegen does (faabric::util::isWasm -> "File is not a
//    wasm binary");
//  - wasm_runtime_load, aot_create_comp_data("x86_64"), aot_create_comp_context with faasm's
//    AOTCompOption (isSgx=false), aot_compile_wasm, aot_emit_aot_file to a temp file, which is
//    removed again (faasm reads it back and deletes it).
// Process-global state kept across inputs: the WAMR runtime and LLVM target initialisation, which
// faasm also does once per process. Every module, comp data/context and temp file is per input.
#include <aot_export.h>
#include <wasm_export.h>

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <unistd.h>
#include <vector>

extern "C" void bh_log_set_verbose_level(uint32_t level);

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    RuntimeInitArgs initArgs;
    std::memset(&initArgs, 0, sizeof(initArgs));
    initArgs.mem_alloc_type = Alloc_With_System_Allocator;
    if (!wasm_runtime_full_init(&initArgs)) {
        __builtin_trap();
    }
    bh_log_set_verbose_level(0);
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    static const uint8_t magic[4] = { 0x00, 0x61, 0x73, 0x6d };
    if (size < 4 || std::memcmp(data, magic, 4) != 0) {
        return -1; // wamrCodegen throws before loading (faabric::util::isWasm)
    }
    std::vector<uint8_t> wasmBytes(data, data + size);
    char errorBuffer[128];
    std::memset(errorBuffer, 0, sizeof(errorBuffer));
    wasm_module_t module = wasm_runtime_load(
      wasmBytes.data(), (uint32_t)wasmBytes.size(), errorBuffer, sizeof(errorBuffer));
    if (module == nullptr) {
        return 0; // "Failed to load wasm module"
    }

    aot_comp_data_t compData = aot_create_comp_data(module, "x86_64", false);
    if (compData != nullptr) {
        AOTCompOption option = { 0 };
        option.opt_level = 3;
        option.size_level = 3;
        option.output_format = AOT_FORMAT_FILE;
        option.bounds_checks = 0;
        option.enable_bulk_memory = true;
        option.enable_bulk_memory_opt = true;
        option.enable_thread_mgr = true;
        option.enable_ref_types = true;
        option.is_jit_mode = false;
        option.enable_simd = true;
        aot_comp_context_t compCtx = aot_create_comp_context(compData, &option);
        if (compCtx != nullptr) {
            if (aot_compile_wasm(compCtx)) {
                const char* tmpdir = std::getenv("TMPDIR");
                std::string path = std::string(tmpdir && *tmpdir ? tmpdir : "/tmp")
                                   + "/wamr-codegen-XXXXXX";
                int fd = mkstemp(&path[0]);
                if (fd >= 0) {
                    close(fd);
                    aot_emit_aot_file(compCtx, compData, path.c_str());
                    unlink(path.c_str());
                }
            }
            aot_destroy_comp_context(compCtx);
        }
        aot_destroy_comp_data(compData);
    }
    wasm_runtime_unload(module);
    return 0;
}
