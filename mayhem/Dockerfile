# syntax=docker/dockerfile:1.7
#
# Commit image for faasm. faasm's upload/codegen path (src/wavm/codegen.cpp: wasm::wavmCodegen)
# parses user-uploaded WebAssembly (binary or WAST text) with faasm's WAVM fork, which upstream
# fetches at configure time (cmake/ExternalProjects.cmake, FetchContent wavm_ext). That fork is
# cached here, pinned to the same commit, under /opt/toolchains/deps (SPEC §6.2 item 19), and
# mayhem/build.sh builds it from there with the fuzz flags (it is the fuzzed code). The same holds
# for faasm's WAMR fork (FetchContent wamr_ext), whose loader wasm::wamrCodegen calls first.
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
ARG SOURCE_DATE_EPOCH
ARG SANITIZER_FLAGS
ARG COVERAGE_FLAGS=
ARG MAYHEM_JOBS=

# faasm/WAVM @ the commit faasm pins in cmake/ExternalProjects.cmake.
USER root
ARG WAVM_SHA=6f4a663826f41d87d43203c9747253f8ecb3a1c0
ARG WAVM_SHA256=eafe08a02a5404491d06bf9d9f9450a4b8cbc3a4ccb24d10d058790b7bdf675b
RUN d=/opt/toolchains/deps/wavm-${WAVM_SHA} && mkdir -p "$d/src" \
 && curl -fsSL -o /tmp/wavm.tgz https://github.com/faasm/WAVM/archive/${WAVM_SHA}.tar.gz \
 && echo "${WAVM_SHA256}  /tmp/wavm.tgz" | sha256sum -c - \
 && tar -xzf /tmp/wavm.tgz --strip-components=1 -C "$d/src" \
 && rm -f /tmp/wavm.tgz && chmod -R a+rX,a-w "$d"
# faasm/wasm-micro-runtime @ the commit faasm pins in cmake/ExternalProjects.cmake.
ARG WAMR_SHA=1bf99ccebaf40390c7366ffadac8113d4b9d425f
ARG WAMR_SHA256=cb7c5aa058fceb3fd5878a98ca3941c19de3e534240cd3d08781cde35b19d8d0
RUN d=/opt/toolchains/deps/wamr-${WAMR_SHA} && mkdir -p "$d/src" \
 && curl -fsSL -o /tmp/wamr.tgz https://github.com/faasm/wasm-micro-runtime/archive/${WAMR_SHA}.tar.gz \
 && echo "${WAMR_SHA256}  /tmp/wamr.tgz" | sha256sum -c - \
 && tar -xzf /tmp/wamr.tgz --strip-components=1 -C "$d/src" \
 && rm -f /tmp/wamr.tgz && chmod -R a+rX,a-w "$d"
# LLVM 17 (the major faasm builds against) for WAMR's AOT compiler, which wasm::wamrCodegen runs.
ARG LLVM17_VERSION=1:17.0.6-22+b2
RUN apt-get update && apt-get install -y --no-install-recommends \
      llvm-17-dev=${LLVM17_VERSION} llvm-17=${LLVM17_VERSION} \
 && rm -rf /var/lib/apt/lists/*
ENV WAMR_SRC=/opt/toolchains/deps/wamr-1bf99ccebaf40390c7366ffadac8113d4b9d425f/src
ENV WAVM_SRC=/opt/toolchains/deps/wavm-6f4a663826f41d87d43203c9747253f8ecb3a1c0/src

USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
