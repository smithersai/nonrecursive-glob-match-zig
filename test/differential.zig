const std = @import("std");
const glob = @import("root.zig");
test "published matcher differential" {
    const a = std.testing.allocator;
    var lines = std.mem.tokenizeScalar(u8, @embedFile("cases.tsv"), '\n');
    var count: usize = 0;
    var failures: usize = 0;
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, '\t');
        const pattern = fields.next().?;
        const input = fields.next().?;
        const flags = try std.fmt.parseInt(u8, fields.next().?, 10);
        const form = try std.fmt.parseInt(u8, fields.next().?, 10);
        const want = fields.next().?[0] == '1';
        var m = try glob.Matcher.init(a, pattern, .{
            .dot = flags & 1 != 0,
            .nocase = flags & 2 != 0,
            .noext = flags & 4 != 0,
            .range_mark = if (flags & 8 != 0) '#' else null,
            .normalize = @fromBackingInt(@intCast(form)),
        });
        defer m.deinit();
        const got = try m.matches(a, input);
        if (got != want or try m.matchesUnchecked(a, input) != want) {
            if (failures < 16) std.debug.print("mismatch: {s}\n", .{line});
            failures += 1;
        }
        count += 1;
    }
    std.debug.print("{d} reference cases, {d} mismatches\n", .{ count, failures });
    try std.testing.expect(count > 18000);
    try std.testing.expectEqual(0, failures);
}
