const std = @import("std");
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const mod = b.addModule("glob", .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .link_libc = true });
    // Compile the real C bridge separately. Clang emits a different PC
    // table format from Zig 0.17.1, so mixing the two in an instrumented
    // test binary aborts the Zig fuzzer before it runs its first input.
    const bridge = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    bridge.addCSourceFile(.{ .file = b.path("src/icu.c"), .flags = &.{"-std=c11"} });
    mod.linkLibrary(b.addLibrary(.{ .name = "glob-icu", .root_module = bridge }));
    mod.linkSystemLibrary("icuuc", .{});
    const tests = b.addTest(.{ .root_module = mod });
    b.step("test", "Run unit tests").dependOn(&b.addRunArtifact(tests).step);
    const exe = b.addExecutable(.{ .name = "example", .root_module = b.createModule(.{
        .root_source_file = b.path("examples/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "glob", .module = mod }},
    }) });
    b.step("example", "Run the example").dependOn(&b.addRunArtifact(exe).step);
    b.getInstallStep().dependOn(&exe.step);

    const lean = b.addSystemCommand(&.{ "lean", "-DwarningAsError=true", "--run" });
    lean.addFileArg(b.path("test/Spans.lean"));
    const model = b.createModule(.{
        .root_source_file = b.path("test/model.zig"),
        .target = target,
        .optimize = optimize,
    });
    model.addImport("glob", mod);
    model.addAnonymousImport("model_cases", .{ .root_source_file = lean.captureStdOut(.{}) });
    const check = b.addTest(.{ .root_module = model });
    b.step("test-model", "Compare negative extglobs with the Lean model").dependOn(&b.addRunArtifact(check).step);
}
