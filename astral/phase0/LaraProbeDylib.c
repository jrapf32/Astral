// Phase 0 feasibility probe: harmless dylib loaded into SpringBoard via RemoteCall.
__attribute__((visibility("default")))
int lara_probe_ping(void) {
    return 0x1337;
}
