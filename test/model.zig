// SPDX-License-Identifier: BlueOak-1.0.0
const std = @import("std");
const glob = @import("glob");
const t = std.testing;

test "negative extglob endpoints agree with the Lean span model" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("model_cases"), '\n');
    var count: usize = 0;
    var storage: [16384]u8 = undefined;
    while (lines.next()) |line| {
        errdefer std.debug.print("negative span: {s}\n", .{line});
        var parts = std.mem.splitScalar(u8, line, '\t');
        const pattern = parts.next() orelse return error.MissingPattern;
        const text = parts.next() orelse return error.MissingText;
        const answer = parts.next() orelse return error.MissingAnswer;
        try t.expect(parts.next() == null);
        var backing = std.heap.BufferFirstAllocator.init(&storage, t.allocator);
        const a = backing.allocator();
        var compiled = try glob.Matcher.init(a, pattern, .{});
        defer compiled.deinit();
        const expected = std.mem.eql(u8, answer, "true");
        try t.expect(expected or std.mem.eql(u8, answer, "false"));
        try t.expectEqual(expected, try compiled.matches(a, text));
        count += 1;
    }
    try t.expectEqual((1 + 3 + 9 + 27 + 81 + 243) * 3 * 3 * 3, count);
}
