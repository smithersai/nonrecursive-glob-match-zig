const std = @import("std");
const glob = @import("glob");
pub fn main() !void {
    const allocator = std.heap.page_allocator;
    var matcher = try glob.Matcher.init(allocator, "a*a!(y|z)", .{});
    defer matcher.deinit();
    for ([_][]const u8{ "abcay", "abcax", "aa" }) |s| {
        std.debug.print("{s} -> {}\n", .{ s, try matcher.matches(allocator, s) });
    }
}
