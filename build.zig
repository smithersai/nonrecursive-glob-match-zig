const std = @import("std");
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const mod = b.addModule("glob", .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .link_libc = true });
    mod.addCSourceFile(.{ .file = b.path("src/icu.c"), .flags = &.{"-std=c11"} });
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
}
