// Fuzzes the parse/validate half of faasm's upload codegen, wasm::wavmCodegen
// (src/wavm/codegen.cpp). The upload server (PUT /f/<user>/<func>) and codegen_func pass the
// user-uploaded function bytes to it. It sets the same feature flags, then dispatches exactly as
// wavmCodegen does: bytes that start with the wasm magic (faabric::util::isWasm) go to
// WASM::loadBinaryModule, anything else to WAST::parseModule. Both run full IR validation.
// The LLVM half (Runtime::compileModule) is not built here: faasm's WAVM fork needs LLVM 17,
// which the base image does not ship.
#include <WAVM/IR/Module.h>
#include <WAVM/IR/Types.h>
#include <WAVM/WASM/WASM.h>
#include <WAVM/WASTParse/WASTParse.h>

#include <cstdint>
#include <cstring>
#include <vector>

using namespace WAVM;

// faabric/src/util/files.cpp isWasm: first four bytes are "\0asm".
static bool isWasm(const std::vector<uint8_t>& bytes)
{
    static const uint8_t magic[4] = { 0x00, 0x61, 0x73, 0x6d };
    return bytes.size() >= 4 && std::memcmp(bytes.data(), magic, 4) == 0;
}

static void setFeatures(IR::Module& moduleIR)
{
    moduleIR.featureSpec.atomics = true;
    moduleIR.featureSpec.extendedNameSection = true;
    moduleIR.featureSpec.nonTrappingFloatToInt = true;
    moduleIR.featureSpec.simd = true;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    std::vector<uint8_t> bytes(data, data + size);
    IR::Module moduleIR;
    setFeatures(moduleIR);

#ifdef FAASM_FUZZ_WAST_ONLY
    // WAST-only target: wavmCodegen sends wasm-magic input to the binary parser, so those inputs
    // belong to the other target.
    if (isWasm(bytes)) {
        return -1;
    }
#else
    if (isWasm(bytes)) {
        WASM::LoadError loadError;
        WASM::loadBinaryModule(bytes.data(), bytes.size(), moduleIR, &loadError);
        return 0;
    }
#endif
    // WAVM's WAST lexer requires the last byte of the buffer to be NUL (Lib/WASTParse/Lexer.cpp:
    // WAVM_ERROR_UNLESS(string[stringLength - 1] == 0)). wavmCodegen passes the uploaded bytes as
    // they are, so a text upload without a trailing NUL aborts there on every input; the harness
    // terminates the copy so the fuzzer reaches the lexer, parser and validator behind that check.
    bytes.push_back(0);
    std::vector<WAST::Error> parseErrors;
    WAST::parseModule((const char*)bytes.data(), bytes.size(), moduleIR, parseErrors);
    return 0;
}
