/// Rockbox calls this from plugin/hello.c's plugin_start. Demonstrates the
/// full round trip: not just Swift code executing on device, but Swift
/// calling back into Rockbox itself through the CRockbox shim.
@_cdecl("swift_hello")
public func swift_hello(_ n: Int32) -> Int32 {
    Rockbox.splash("Hello from Swift!", seconds: 1)
    return n &+ 42
}
