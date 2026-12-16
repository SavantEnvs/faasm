/* Test helper for mayhem/test.sh: loads a .wasm with faasm's WAMR fork (wasm_runtime_load, the
 * first step of wasm::wamrCodegen) and prints "<kind> <name>" for each export, or
 * "load error: <msg>" and exits 1 if the loader rejects the module. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasm_export.h>
void bh_log_set_verbose_level(uint32_t level);

int main(int argc, char **argv)
{
    if (argc != 2) { fprintf(stderr, "usage: %s file.wasm\n", argv[0]); return 2; }
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 2; }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    unsigned char *buf = malloc(n > 0 ? n : 1);
    if (fread(buf, 1, n, f) != (size_t)n) { fclose(f); return 2; }
    fclose(f);
    RuntimeInitArgs args;
    memset(&args, 0, sizeof(args));
    args.mem_alloc_type = Alloc_With_System_Allocator;
    if (!wasm_runtime_full_init(&args)) return 2;
    bh_log_set_verbose_level(0); /* WAMR logs unresolved imports to stdout; keep the export list clean */
    char err[128] = { 0 };
    wasm_module_t m = wasm_runtime_load(buf, (uint32_t)n, err, sizeof(err));
    if (!m) { printf("load error: %s\n", err); free(buf); return 1; }
    int32_t count = wasm_runtime_get_export_count(m);
    for (int32_t i = 0; i < count; i++) {
        wasm_export_t e;
        wasm_runtime_get_export_type(m, i, &e);
        printf("%d %s\n", (int)e.kind, e.name);
    }
    wasm_runtime_unload(m);
    wasm_runtime_destroy();
    free(buf);
    return 0;
}
