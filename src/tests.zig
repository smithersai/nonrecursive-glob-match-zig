const std = @import("std");
const glob = @import("root.zig");
const t = std.testing;
const a = t.allocator;
fn check(pattern: []const u8, input: []const u8, opts: glob.Options, expected: bool) !void {
    var m = try glob.Matcher.init(a, pattern, opts);
    defer m.deinit();
    try t.expectEqual(expected, try m.matches(a, input));
    try t.expectEqual(expected, try m.matchesUnchecked(a, input));
}
test "nested extglobs and empty alternatives" {
    try check("a*a!(y|z)", "abcay", .{}, false);
    try check("a*a!(y|z)", "abcax", .{}, true);
    try check("*(@(one|two)|)x", "onetwoonex", .{}, true);
    try check("!(!(a))", "a", .{}, true);
    try check("!(!(a))", "ab", .{}, false);
}
test "unicode" {
    try check("[[:alpha:]]?", "é😀", .{}, true);
    try check("[A-Z]", "K", .{ .nocase = true }, true);
    try check("e\u{301}", "é", .{ .normalize = .nfc }, true);
    try check("＊", "foo", .{ .normalize = .nfkc }, false);
}
test "ranges" {
    try check("n#-05..3#", "n003", .{ .range_mark = '#' }, true);
    try check("#10..1#", "7", .{ .range_mark = '#' }, true);
}

test "path boundary and invalid UTF-8 are typed errors" {
    try t.expectError(error.PathSeparator, glob.Matcher.init(a, "a/b", .{}));
    try t.expectError(error.InvalidUtf8, glob.Matcher.init(a, "\xff", .{}));
    var m = try glob.Matcher.init(a, "*", .{});
    defer m.deinit();
    try t.expectError(error.PathSeparator, m.matches(a, "a/b"));
    try t.expectError(error.InvalidUtf8, m.matches(a, "\xff"));
    try t.expect(try m.matches(a, "name"));
}
test "wildcards cannot consume reserved path components" {
    try check(".*", ".", .{ .dot = true }, false);
    try check("@(.|..)", "..", .{}, true);
    try check("*.js", ".js", .{}, false);
    try check("*.js", ".js", .{ .dot = true }, true);
    try check("[.]x", ".x", .{}, false);
    try check("\\*.js", "*.js", .{}, true);
}
test "malformed expressions follow the literal and invalid-class rules" {
    try check("@(a|b", "@(a|b", .{}, true);
    try check("@(a|b)", "@(a|b)", .{ .noext = true }, true);
    try check("[z-a]", "z", .{}, false);
    try check("[z-aa]", "a", .{}, true);
    try check("[", "[", .{}, true);
    try check("\\", "\\", .{}, true);
}
test "matching limits are explicit, including inside negative alternatives" {
    var m = try glob.Matcher.init(a, "!(a)", .{ .max_states = 3 });
    defer m.deinit();
    try t.expectError(error.MatchLimit, m.matches(a, "b"));
    var tiny = try glob.Matcher.init(a, "!(a)", .{ .max_steps = 1 });
    defer tiny.deinit();
    try t.expectError(error.MatchLimit, tiny.matches(a, "b"));
}
test "deep extglobs compile and match without recursion" {
    var pattern: std.ArrayList(u8) = .empty;
    defer pattern.deinit(a);
    for (0..4096) |_| try pattern.appendSlice(a, "@(");
    try pattern.append(a, 'x');
    for (0..4096) |_| try pattern.append(a, ')');
    try check(pattern.items, "x", .{}, true);
}
test "repeated stars with a failing suffix do bounded work" {
    var text: [2049]u8 = undefined;
    @memset(&text, 'a');
    text[text.len - 1] = 'b';
    try check("a*a*a*a*a*a*a*a*a*a*a*a", &text, .{}, false);
}

test "documented consumer pattern" {
    try check("+([[:alpha:]])-#01..12#.zig", "April-04.ZIG", .{ .range_mark = '#', .nocase = true }, true);
    try check("+([[:alpha:]])-#01..12#.zig", "April-13.ZIG", .{ .range_mark = '#', .nocase = true }, false);
}

test "an optional extglob accepts at most one alternative before the suffix" {
    try check("file?(.spec|.test).zig", "file.zig", .{}, true);
    try check("file?(.spec|.test).zig", "file.spec.zig", .{}, true);
    try check("file?(.spec|.test).zig", "file.test.zig", .{}, true);
    try check("file?(.spec|.test).zig", "file.spec.test.zig", .{}, false);
}

test "negated classes, escaped brackets and trailing hyphens" {
    try check("[!a-z]", "A", .{ .nocase = true }, false);
    try check("[!a-z]", "7", .{ .nocase = true }, true);
    try check("[^[:graph:]]", " ", .{}, true);
    try check("[^[:graph:]]", "é", .{}, false);
    try check("[\\]-]", "]", .{}, true);
    try check("[\\]-]", "-", .{}, true);
    try check("[\\]-]", "a", .{}, false);
    try check("[[]", "[", .{}, true);
}

test "decomposition counts supplementary characters as one scalar" {
    try check("é?", "e\u{301}😀", .{ .normalize = .nfd }, true);
    try check("😀??", "😀ﬁ", .{ .normalize = .nfd }, false);
    try check("😀??", "😀ﬁ", .{ .normalize = .nfkd }, true);
    try check("A", "𝐀", .{ .normalize = .nfkd }, true);
}

fn compileWithAllocator(allocator: std.mem.Allocator) !void {
    var m = try glob.Matcher.init(allocator, "+([[:alpha:]]|[[:graph:]])-?(é)", .{ .normalize = .nfd });
    defer m.deinit();
}

test "matcher compilation propagates allocation failures and cleans up" {
    try t.checkAllAllocationFailures(a, compileWithAllocator, .{});
}
