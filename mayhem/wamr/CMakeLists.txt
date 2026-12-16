# Builds faasm's WAMR fork (pinned in cmake/ExternalProjects.cmake) as a static library with the
# options faasm's src/wamr/CMakeLists.txt sets, against LLVM 17 (Debian's llvm-17-dev, the LLVM
# major faasm uses): interpreter loader + AOT loader + the LLVM AOT compiler that wasm::wamrCodegen
# drives. As in faasm, WAMR_BUILD_JIT 1 pulls in the compiler (and forces the classic interpreter
# loader), -DWASM_ENABLE_JIT=1 is removed again, and -DWASM_ENABLE_WAMR_COMPILER=1 is defined.
cmake_minimum_required(VERSION 3.14)
project(faasm_wamr LANGUAGES ASM C CXX)

if(NOT DEFINED WAMR_ROOT_DIR)
  message(FATAL_ERROR "set -DWAMR_ROOT_DIR")
endif()
if(NOT DEFINED LLVM_DIR)
  message(FATAL_ERROR "set -DLLVM_DIR (LLVM 17's lib/cmake/llvm)")
endif()

set(WAMR_BUILD_PLATFORM "linux")
set(WAMR_BUILD_TARGET X86_64)
set(WAMR_BUILD_SPEC_TEST 0)
add_definitions(-DWAMR_FAASM=1)
set(WAMR_BUILD_INTERPRETER 1)
set(WAMR_BUILD_AOT 1)
set(WAMR_BUILD_JIT 1)
set(WAMR_BUILD_LAZY_JIT 0)
set(WAMR_BUILD_LIBC_BUILTIN 1)
set(WAMR_BUILD_LIBC_WASI 1)
set(WAMR_BUILD_LIB_PTHREAD 0)
set(WAMR_BUILD_THREAD_MGR 1)
set(WAMR_BUILD_SHARED_MEMORY 1)
set(WAMR_BUILD_SIMD 1)
set(WAMR_BUILD_MULTI_MODULE 1)
set(WAMR_BUILD_BULK_MEMORY 1)
set(WAMR_BUILD_REF_TYPES 1)
set(WAMR_DISABLE_HW_BOUND_CHECK 0)
add_definitions(-DWASM_ENABLE_WAMR_COMPILER=1)

include(${WAMR_ROOT_DIR}/build-scripts/runtime_lib.cmake)
remove_definitions("-DWASM_ENABLE_JIT=1")
add_library(vmlib STATIC ${WAMR_RUNTIME_LIB_SOURCE})
target_compile_options(vmlib PRIVATE -Wno-everything)

