// SPDX-License-Identifier: BlueOak-1.0.0
const std = @import("std");
const Allocator = std.mem.Allocator;
pub const Form = enum(c_int) { none, nfc, nfd, nfkc, nfkd };
pub const Set = opaque {};
pub extern fn glob_fold(c: u32) u32;
pub extern fn glob_set() ?*Set;
pub extern fn glob_free(set: *Set) void;
pub extern fn glob_add(set: *Set, lo: u32, hi: u32) void;
pub extern fn glob_close_case(set: *Set) void;
pub extern fn glob_has(set: *const Set, c: u32) c_int;
pub extern fn glob_property(set: *Set, pattern: [*:0]const u8) c_int;
extern fn glob_normalize(form: Form, src: [*]const u16, n: i32, dst: ?[*]u16, cap: i32) i32;

pub fn decode(a: Allocator, s: []const u8) ![]const u21 {
    const view = std.unicode.Utf8View.init(s) catch return error.InvalidUtf8;
    var it = view.iterator();
    var out: std.ArrayList(u21) = .empty;
    while (it.nextCodepoint()) |cp| try out.append(a, cp);
    return out.items;
}

pub fn normalize(a: Allocator, input: []const u21, form: Form) ![]const u21 {
    if (form == .none or input.len == 0) return input;
    if (input.len > std.math.maxInt(i32) / 2) return error.MatchLimit;
    var src: std.ArrayList(u16) = .empty;
    for (input) |c| {
        if (c < 0x10000) {
            try src.append(a, @intCast(c));
        } else {
            try src.append(a, @intCast(0xd800 + ((c - 0x10000) >> 10)));
            try src.append(a, @intCast(0xdc00 + (c & 1023)));
        }
    }
    const n = glob_normalize(form, src.items.ptr, @intCast(src.items.len), null, 0);
    if (n < 0) return error.UnicodeFailure;
    const buf = try a.alloc(u16, @intCast(n));
    if (glob_normalize(form, src.items.ptr, @intCast(src.items.len), buf.ptr, n) != n) return error.UnicodeFailure;
    var out: std.ArrayList(u21) = .empty;
    var i: usize = 0;
    while (i < buf.len) : (i += 1) {
        const first: u21 = buf[i];
        if (first >= 0xd800 and first <= 0xdbff) {
            i += 1;
            try out.append(a, 0x10000 + ((first - 0xd800) << 10) + (buf[i] - 0xdc00));
        } else try out.append(a, first);
    }
    return out.items;
}

test "ICU rejects a missing normalization form without writing to the buffer" {
    // normalize() bypasses the C shim for .none. A direct call cannot
    // silently select one of the four normalization algorithms instead.
    const input = [_]u16{ 'e', 0x301 };
    var output = [_]u16{ 0xaaaa, 0xbbbb };
    try std.testing.expectEqual(-1, glob_normalize(.none, &input, input.len, &output, output.len));
    try std.testing.expectEqualSlices(u16, &.{ 0xaaaa, 0xbbbb }, &output);
    try std.testing.expectEqual(1, glob_normalize(.nfc, &input, input.len, &output, output.len));
    try std.testing.expectEqual(0xe9, output[0]);
}

test "a malformed ICU pattern leaves the existing set reusable" {
    const set = glob_set() orelse return error.UnicodeFailure;
    defer glob_free(set);
    glob_add(set, 'z', 'z');
    try std.testing.expectEqual(0, glob_property(set, "[a-"));
    try std.testing.expect(glob_has(set, 'z') != 0);
    try std.testing.expectEqual(0, glob_has(set, 'a'));
    try std.testing.expectEqual(1, glob_property(set, "[a-c]"));
    try std.testing.expect(glob_has(set, 'b') != 0);
    try std.testing.expect(glob_has(set, 'z') != 0);
}
