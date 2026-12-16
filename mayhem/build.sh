#!/usr/bin/env bash
# mayhem/build.sh — builds faasm's WAVM fork (pinned in cmake/ExternalProjects.cmake, cached in the
# image under /opt/toolchains/deps) with the fuzz flags, the codegen-parse harnesses against it, and
# an uninstrumented WAVM build whose `wavm assemble/disassemble` CLI mayhem/test.sh drives.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
: "${WAMR_SRC:=/opt/toolchains/deps/wamr-1bf99ccebaf40390c7366ffadac8113d4b9d425f/src}"
: "${WAVM_SRC:=/opt/toolchains/deps/wavm-6f4a663826f41d87d43203c9747253f8ecb3a1c0/src}"
export CC CXX
cd "$SRC"

# Same options faasm uses for its fork (static libs), minus the LLVM-backed runtime: faasm's WAVM
# fork targets LLVM 17, which the base image does not ship.
WAVM_OPTS=(-G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DWAVM_ENABLE_RUNTIME=OFF
  -DWAVM_ENABLE_STATIC_LINKING=ON -DWAVM_ENABLE_FUZZ_TARGETS=OFF -DWAVM_ENABLE_UNWIND=OFF)
# Build dirs live under mayhem/build/ (gitignored by upstream's `build/` rule).
B="$SRC/mayhem/build"

# 1) Instrumented WAVM (the fuzzed code). UBSan's `alignment` check is relaxed (only that one):
#    WAVM's operator-stream encoder (Include/WAVM/IR/Operators.h, OpcodeAndImm) stores immediates
#    unaligned by design, which fires on every function body that has an i32.const. ASan and the
#    rest of UBSan stay on and halting.
FUZZ_FLAGS="$SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link"
WAMR_SAN_FLAGS="$SANITIZER_FLAGS"   # WAMR keeps the full set (no alignment relax)
case "$SANITIZER_FLAGS" in *undefined*|*alignment*) SANITIZER_FLAGS="$SANITIZER_FLAGS -fno-sanitize=alignment"; FUZZ_FLAGS="$FUZZ_FLAGS -fno-sanitize=alignment";; esac
cmake -S "$WAVM_SRC" -B "$B/wavm-fuzz" "${WAVM_OPTS[@]}" \
  -DCMAKE_C_FLAGS="$FUZZ_FLAGS" -DCMAKE_CXX_FLAGS="$FUZZ_FLAGS"
ninja -C "$B/wavm-fuzz" -j"$MAYHEM_JOBS" libWAVM.a

WAVM_INC=(-I"$WAVM_SRC/Include" -I"$B/wavm-fuzz/Include")
WAVM_LIBS=("$B/wavm-fuzz/libWAVM.a" -lpthread -ldl)

# 2) Harnesses: fuzzer + standalone reproducer each.
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$B/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$B/standalone_main.o"
build_harness() { # <name> <extra flags...>
  local name="$1"; shift
  $CXX -std=c++17 -DWAVM_API= $SANITIZER_FLAGS $DEBUG_FLAGS "$@" "${WAVM_INC[@]}" -c \
    "$SRC/mayhem/harnesses/wavm_codegen_fuzz.cpp" -o "$B/$name.o"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$B/$name.o" "$B/lsan_off.o" \
    "${WAVM_LIBS[@]}" -o "$SRC/mayhem/build/$name"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$B/$name.o" "$B/standalone_main.o" "$B/lsan_off.o" \
    "${WAVM_LIBS[@]}" -o "$SRC/mayhem/build/$name-standalone"
}
build_harness wavm_codegen_fuzz
build_harness wavm_wast_fuzz -DFAASM_FUZZ_WAST_ONLY

# 2b) faasm's WAMR fork (wamrCodegen: loader + LLVM AOT compiler), instrumented, with its own
#     harness. Its options are faasm's src/wamr/CMakeLists.txt, in mayhem/wamr/CMakeLists.txt.
#     LLVM 17 (Debian llvm-17-dev, installed by the Dockerfile) stays uninstrumented.
: "${LLVM_DIR:=/usr/lib/llvm-17/lib/cmake/llvm}"
LLVM_CONFIG="${LLVM_DIR%/lib/cmake/llvm}/bin/llvm-config"
WAMR_LLVM_LIBS=($("$LLVM_CONFIG" --link-shared --ldflags --libs core lto executionengine mcjit))
# WAMR's CMake (build-scripts/version.cmake) configure_file()s core/version.h INTO its source tree,
# and deps/ is read-only, so build from a writable copy under the gitignored mayhem/build/. `cp -u`
# only copies newer files, so a re-run keeps mtimes and stays incremental.
WAMR_ROOT="$B/wamr-src"
mkdir -p "$WAMR_ROOT"
cp -r -u --preserve=timestamps "$WAMR_SRC/." "$WAMR_ROOT/"
chmod -R u+w "$WAMR_ROOT"
# -ffile-prefix-map points debug info (and __FILE__) back at the pinned deps/ source, so WAMR
# frames in backtraces show /opt/toolchains/deps/wamr-<sha>/src paths, not the mayhem/build copy.
WAMR_MAP="-ffile-prefix-map=$WAMR_ROOT=$WAMR_SRC"
WAMR_FUZZ_FLAGS="$WAMR_SAN_FLAGS $DEBUG_FLAGS $WAMR_MAP -fsanitize=fuzzer-no-link"
cmake -S "$SRC/mayhem/wamr" -B "$B/wamr-fuzz" -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DWAMR_ROOT_DIR="$WAMR_ROOT" -DLLVM_DIR="$LLVM_DIR" -DCMAKE_C_FLAGS="$WAMR_FUZZ_FLAGS" -DCMAKE_CXX_FLAGS="$WAMR_FUZZ_FLAGS" \
  -DCMAKE_ASM_FLAGS="$DEBUG_FLAGS"
ninja -C "$B/wamr-fuzz" -j"$MAYHEM_JOBS"
WAMR_INC=(-I"$WAMR_ROOT/core/iwasm/include")
$CXX -std=c++17 $WAMR_SAN_FLAGS $DEBUG_FLAGS "${WAMR_INC[@]}" -c \
  "$SRC/mayhem/harnesses/wamr_codegen_fuzz.cpp" -o "$B/wamr_codegen_fuzz.o"
$CXX $WAMR_SAN_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$B/wamr_codegen_fuzz.o" "$B/lsan_off.o" \
  "$B/wamr-fuzz/libvmlib.a" "${WAMR_LLVM_LIBS[@]}" -lpthread -lm -ldl -o "$SRC/mayhem/build/wamr_codegen_fuzz"
$CXX $WAMR_SAN_FLAGS $DEBUG_FLAGS "$B/wamr_codegen_fuzz.o" "$B/standalone_main.o" "$B/lsan_off.o" \
  "$B/wamr-fuzz/libvmlib.a" "${WAMR_LLVM_LIBS[@]}" -lpthread -lm -ldl -o "$SRC/mayhem/build/wamr_codegen_fuzz-standalone"

# 3) Test build with normal flags: the `wavm` CLI (assemble/disassemble), run by mayhem/test.sh.
cmake -S "$WAVM_SRC" -B "$B/wavm-test" "${WAVM_OPTS[@]}" \
  -DCMAKE_C_FLAGS="$COVERAGE_FLAGS" -DCMAKE_CXX_FLAGS="$COVERAGE_FLAGS"
ninja -C "$B/wavm-test" -j"$MAYHEM_JOBS" bin/wavm
cmake -S "$SRC/mayhem/wamr" -B "$B/wamr-test" -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DWAMR_ROOT_DIR="$WAMR_ROOT" -DLLVM_DIR="$LLVM_DIR" -DCMAKE_C_FLAGS="$COVERAGE_FLAGS" -DCMAKE_CXX_FLAGS="$COVERAGE_FLAGS"
ninja -C "$B/wamr-test" -j"$MAYHEM_JOBS"
$CC -O1 $COVERAGE_FLAGS "${WAMR_INC[@]}" "$SRC/mayhem/tests/wamr_exports.c" \
  "$B/wamr-test/libvmlib.a" "${WAMR_LLVM_LIBS[@]}" -lstdc++ -lpthread -lm -ldl -o "$B/wamr_exports"
