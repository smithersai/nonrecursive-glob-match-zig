// SPDX-License-Identifier: BlueOak-1.0.0
const std = @import("std");
const u = @import("unicode.zig");
const Allocator = std.mem.Allocator;

const Property = struct { name: []const u8, pattern: [:0]const u8, inverted: bool = false };
const properties = [_]Property{
    .{ .name = "[:alnum:]", .pattern = "[[:L:][:Nl:][:Nd:]]" },
    .{ .name = "[:alpha:]", .pattern = "[[:L:][:Nl:]]" },
    .{ .name = "[:ascii:]", .pattern = "[\\u0000-\\u007f]" },
    .{ .name = "[:blank:]", .pattern = "[[:Zs:]\\t]" },
    .{ .name = "[:cntrl:]", .pattern = "[:Cc:]" },
    .{ .name = "[:digit:]", .pattern = "[:Nd:]" },
    .{ .name = "[:graph:]", .pattern = "[[:Z:][:C:]]", .inverted = true },
    .{ .name = "[:lower:]", .pattern = "[:Ll:]" },
    .{ .name = "[:print:]", .pattern = "[:C:]", .inverted = true },
    .{ .name = "[:punct:]", .pattern = "[[:P:][:S:]]" },
    .{ .name = "[:space:]", .pattern = "[[:Z:]\\u0009-\\u000d]" },
    .{ .name = "[:upper:]", .pattern = "[:Lu:]" },
    .{ .name = "[:word:]", .pattern = "[[:L:][:Nl:][:Nd:][:Pc:]]" },
    .{ .name = "[:xdigit:]", .pattern = "[A-Fa-f0-9]" },
};

fn property(s: []const u21) ?Property {
    outer: for (properties) |p| {
        if (s.len < p.name.len) continue;
        for (p.name, 0..) |c, i| if (s[i] != c) continue :outer;
        return p;
    }
    return null;
}

pub const Class = struct {
    set: ?*u.Set = null,
    inverse: ?*u.Set = null,
    negate: bool = false,

    pub fn deinit(self: Class) void {
        if (self.set) |p| u.glob_free(p);
        if (self.inverse) |p| u.glob_free(p);
    }
    fn ensure(self: *Class, inverse: bool) !*u.Set {
        const dst = if (inverse) &self.inverse else &self.set;
        if (dst.* == null) dst.* = u.glob_set() orelse return error.OutOfMemory;
        return dst.*.?;
    }
    pub fn contains(self: Class, c: u21) bool {
        if (self.set) |p| if ((u.glob_has(p, c) != 0) != self.negate) return true;
        if (self.inverse) |p| return (u.glob_has(p, c) != 0) == self.negate;
        return false;
    }
};

pub const Parsed = struct { class: Class, len: usize };
pub fn parse(a: Allocator, s: []const u21, nocase: bool, form: u.Form) !?Parsed {
    var cls: Class = .{};
    var transfer = false;
    defer if (!transfer) cls.deinit();
    var i: usize = 1;
    if (i < s.len and (s[i] == '!' or s[i] == '^')) {
        cls.negate = true;
        i += 1;
    }
    const first = i;
    var start: ?u21 = null;
    while (i < s.len) {
        if (s[i] == ']' and i != first) {
            if (cls.set == null and cls.inverse == null) return .{ .class = .{}, .len = s.len };
            if (nocase) {
                if (cls.set) |p| u.glob_close_case(p);
                if (cls.inverse) |p| u.glob_close_case(p);
            }
            transfer = true;
            return .{ .class = cls, .len = i + 1 };
        }
        if (s[i] == '[') {
            if (property(s[i..])) |prop| {
                if (start != null) return .{ .class = .{}, .len = s.len };
                if (u.glob_property(try cls.ensure(prop.inverted), prop.pattern) == 0) return error.UnicodeFailure;
                i += prop.name.len;
                continue;
            }
        }
        if (s[i] == '\\') {
            i += 1;
            if (i == s.len) break;
        }
        const norm = try u.normalize(a, s[i..][0..1], form);
        const c = if (norm.len == 1) norm[0] else s[i];
        i += 1;
        if (start) |lo| {
            if (lo <= c) u.glob_add(try cls.ensure(false), lo, c);
            start = null;
        } else if (i < s.len and s[i] == '-') {
            i += 1;
            if (i < s.len and s[i] == ']') {
                u.glob_add(try cls.ensure(false), c, c);
                u.glob_add(try cls.ensure(false), '-', '-');
            } else start = c;
        } else u.glob_add(try cls.ensure(false), c, c);
    }
    return null;
}
