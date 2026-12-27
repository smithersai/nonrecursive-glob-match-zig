// SPDX-License-Identifier: BlueOak-1.0.0
//! Integer intervals never expand into a list of alternatives.
const std = @import("std");
const max_safe = 9007199254740991;
pub const Range = struct {
    lo: i64,
    hi: i64,
    width: usize,

    fn read(s: []const u21) ?i64 {
        if (s.len == 0) return null;
        const digits = s[@intFromBool(s[0] == '-')..];
        if (digits.len == 0) return null;
        var n: i64 = 0;
        for (digits) |c| {
            if (c < '0' or c > '9') return null;
            n = n * 10 + (c - '0');
            if (n > max_safe) return null;
        }
        return if (s[0] == '-') -n else n;
    }

    fn padded(s: []const u21) bool {
        const digits = s[@intFromBool(s[0] == '-')..];
        return digits.len > 1 and digits[0] == '0';
    }

    pub fn parse(s: []const u21) ?Range {
        const split = std.mem.findScalar(u21, s, '.') orelse return null;
        if (split + 1 >= s.len or s[split + 1] != '.') return null;
        const a = s[0..split];
        const b = s[split + 2 ..];
        const x = read(a) orelse return null;
        const y = read(b) orelse return null;
        return .{ .lo = @min(x, y), .hi = @max(x, y), .width = if (padded(a) or padded(b)) @max(a.len, b.len) else 0 };
    }

    pub fn accepts(self: Range, s: []const u21) bool {
        if (self.width != 0 and self.width != s.len) return false;
        const n = read(s) orelse return false;
        return !(s[0] == '-' and n == 0) and (self.width != 0 or !padded(s)) and n >= self.lo and n <= self.hi;
    }
};
