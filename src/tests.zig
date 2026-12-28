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
    try check("@(a|[z-a])", "a", .{}, false);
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
    try check("[!a[:graph:]]", "b", .{}, true);
    try check("[[:graph:][:print:]]", " ", .{}, false);
    try check("[\\]-]", "]", .{}, true);
    try check("[\\]-]", "-", .{}, true);
    try check("[\\]-]", "a", .{}, false);
    try check("[[]", "[", .{}, true);
    try check("[]]", "]", .{}, true);
    try check("\\[a\\]", "[a]", .{}, true);
    try check("[ab][[?", "b[[x", .{ .normalize = .nfc }, true);
}

test "a quoted close does not terminate a character class" {
    try check("[a\\]", "[a]", .{}, true);
    try check("[a\\]", "a", .{}, false);
    try check("[a\\]", "]", .{}, false);
    try check("[a\\]]", "]", .{}, true);
    try check("[a\\]]", "a", .{}, true);
    try check("[a\\]]", "[a]", .{}, false);
}

test "unmatched opening brackets normalize as a single literal run" {
    const pattern: [256]u8 = @splat('[');
    var storage: [128 * 1024]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&storage);
    var m = try glob.Matcher.init(fixed.allocator(), &pattern, .{ .normalize = .nfc });
    defer m.deinit();
    try t.expect(try m.matches(a, &pattern));
    try t.expect(try m.matchesUnchecked(a, &pattern));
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

test "a negative group charges the complete span table in scalar units" {
    // Three graph nodes (accept, literal, negative), three input offsets,
    // and one 3x3 table of excluded spans. The emoji occupies one scalar.
    var small = try glob.Matcher.init(a, "!(a)", .{ .max_states = 17 });
    defer small.deinit();
    try t.expectError(error.MatchLimit, small.matches(a, "😀a"));
    try t.expect(try small.matches(a, "😀"));
    try check("!(a)", "😀a", .{ .max_states = 18 }, true);
}

// A small grammar with direct predicates for each possible substring.
// 'X' stands for a single supplementary scalar, so byte counts cannot
// accidentally stand in for codepoint counts.
const atoms = [_][]const u8{ "a", "?", "*", "[ab]", "+(a|b)", "*(ab)", "!(a|?b)", "!(!(a|b))", "@(aa|😀)", "?(ab)" };

fn accepts(atom: u8, s: []const u8) bool {
    const equal = std.mem.eql;
    return switch (atom) {
        0 => equal(u8, s, "a"),
        1 => s.len == 1,
        2 => true,
        3, 7 => s.len == 1 and s[0] != 'X',
        4 => s.len > 0 and std.mem.findScalar(u8, s, 'X') == null,
        5 => blk: {
            if (s.len % 2 != 0) break :blk false;
            for (s, 0..) |c, i| if (c != "ab"[i % 2]) break :blk false;
            break :blk true;
        },
        6 => !equal(u8, s, "a") and !(s.len == 2 and s[1] == 'b'),
        8 => equal(u8, s, "aa") or equal(u8, s, "X"),
        9 => s.len == 0 or equal(u8, s, "ab"),
        else => unreachable,
    };
}

fn checkSpans(pattern: []const u8, text: []const u8) !void {
    var buf: [128]u8 = undefined;
    var source = std.Io.Writer.fixed(&buf);
    var ends: [17]bool = @splat(false);
    ends[0] = true;
    for (pattern) |atom| {
        try source.writeAll(atoms[atom]);
        var next: [17]bool = @splat(false);
        for (0..text.len + 1) |start| {
            if (!ends[start]) continue;
            for (start..text.len + 1) |end| {
                if (accepts(atom, text[start..end])) next[end] = true;
            }
        }
        ends = next;
    }
    var bytes: [64]u8 = undefined;
    var input = std.Io.Writer.fixed(&bytes);
    for (text) |c| {
        if (c == 'X') try input.writeAll("😀") else try input.writeByte(c);
    }

    var storage: [65536]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&storage);
    const alloc = fixed.allocator();
    var m = try glob.Matcher.init(alloc, source.buffered(), .{});
    defer m.deinit();
    @memset(&buf, 0); // the compiled matcher must own the pattern
    try t.expectEqual(ends[text.len], try m.matches(alloc, input.buffered()));
    try t.expectEqual(ends[text.len], try m.matchesUnchecked(alloc, input.buffered()));
}

test "every pair of atoms on all ternary words through length four agrees with span composition" {
    for (0..atoms.len) |i| {
        for (0..atoms.len) |j| {
            for (0..121) |word| {
                var text: [4]u8 = undefined;
                var len: usize = 0;
                var n = word;
                while (n != 0) : (n = (n - 1) / 3) {
                    text[len] = "abX"[(n - 1) % 3];
                    len += 1;
                }
                try checkSpans(&.{ @intCast(i), @intCast(j) }, text[0..len]);
            }
        }
    }
}

fn fuzzSpans(_: void, smith: *t.Smith) !void {
    var p: [8]u8 = undefined;
    var s: [16]u8 = undefined;
    const pattern = p[0..smith.slice(&p)];
    const text = s[0..smith.slice(&s)];
    for (pattern) |*atom| atom.* %= atoms.len;
    for (text) |*c| c.* = "abX"[c.* % 3];
    try checkSpans(pattern, text);
}

test "fuzz extglob complements and repetition against scalar span composition" {
    try t.fuzz({}, fuzzSpans, .{});
}
