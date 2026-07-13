/// The entire Swift side of this plugin: one C-callable entry point,
/// compiled as Embedded Swift for armv4t-none-none-eabi (the iPod Nano 2G's
/// FPU-less ARM940T). `plugin/hello.c` calls this and displays the result,
/// proving Swift code actually ran on the device rather than just linking.
@_cdecl("swift_hello")
public func swift_hello(_ n: Int32) -> Int32 {
    n &+ 42
}
