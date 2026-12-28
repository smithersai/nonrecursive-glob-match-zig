// SPDX-License-Identifier: BlueOak-1.0.0
const std = @import("std");
const unicode = @import("unicode.zig");
const classes = @import("classes.zig");
const Range = @import("range.zig").Range;
const Allocator = std.mem.Allocator;

pub const Options = struct {
    dot: bool = false,
    noext: bool = false,
    nocase: bool = false,
    normalize: unicode.Form = .none,
    range_mark: ?u21 = null,
    max_states: usize = 16 * 1024 * 1024,
    max_steps: usize = 64 * 1024 * 1024,
};

const Token = union(enum) {
    literal: u21,
    any,
    star,
    class: usize,
    range: Range,
    open: u21,
    close: u21,
    bar,
    skip,
};
pub const Node = struct {
    op: union(enum) { accept, literal: u21, any, star, class: usize, range: Range, split: usize, negative: usize },
    next: usize = 0,
};
pub const Graph = struct {
    start: usize,
    nodes: []const Node,
    classes: []const classes.Class,
    negatives: []const usize,
};

fn ext(c: u21) bool {
    return c == '?' or c == '*' or c == '+' or c == '!' or c == '@';
}

// Keep unpaired delimiters literal. A spare token after each opener lets an
// unmatched opener become two literals without moving the remaining tokens.
fn tokenize(a: Allocator, p: []const u21, opts: Options, sets: *std.ArrayList(classes.Class)) ![]Token {
    var tokens: std.ArrayList(Token) = .empty;
    var opens: std.ArrayList(usize) = .empty;
    const noext = opts.noext or (p.len == 3 and ext(p[0]) and p[0] != '!' and p[1] == '(' and p[2] == ')');
    // Avoid parsing and normalizing every suffix of a run of unmatched '['.
    const last_close = std.mem.findScalarLast(u21, p, ']') orelse 0;
    var i: usize = 0;
    while (i < p.len) {
        const c = p[i];
        if (opts.range_mark) |mark| {
            const pos = i + @as(usize, @intFromBool(c == '\\' and i + 1 < p.len and p[i + 1] == mark));
            if (p[pos] == mark) {
                const start = pos + 1;
                if (std.mem.findScalarPos(u21, p, start, mark)) |end| {
                    if (Range.parse(p[start..end])) |r| {
                        try tokens.append(a, .{ .range = r });
                        i = end + 1;
                        continue;
                    }
                }
            }
        }
        if (c == '\\') {
            if (i + 1 < p.len) i += 1;
            try tokens.append(a, .{ .literal = p[i] });
            i += 1;
            continue;
        }
        if (c == '[' and i < last_close) {
            try sets.ensureUnusedCapacity(a, 1);
            if (try classes.parse(a, p[i..], opts.nocase, opts.normalize)) |parsed| {
                sets.appendAssumeCapacity(parsed.class);
                try tokens.append(a, .{ .class = sets.items.len - 1 });
                i += parsed.len;
                continue;
            }
        }
        if (!noext and ext(c) and i + 1 < p.len and p[i + 1] == '(') {
            try opens.append(a, tokens.items.len);
            try tokens.append(a, .{ .open = c });
            try tokens.append(a, .skip);
            i += 2;
            continue;
        }
        if (c == ')' and opens.items.len != 0) {
            try tokens.append(a, .{ .close = tokens.items[opens.pop().?].open });
        } else if (c == '|' and opens.items.len != 0) {
            try tokens.append(a, .bar);
        } else try tokens.append(a, switch (c) {
            '*' => .star,
            '?' => .any,
            else => .{ .literal = c },
        });
        i += 1;
    }
    for (opens.items) |j| {
        const opener = tokens.items[j].open;
        tokens.items[j] = .{ .literal = opener };
        tokens.items[j + 1] = .{ .literal = '(' };
    }
    var depth: usize = 0;
    for (tokens.items) |*t| switch (t.*) {
        .open => depth += 1,
        .close => depth -= 1,
        .bar => if (depth == 0) {
            t.* = .{ .literal = '|' };
        },
        else => {},
    };
    return tokens.items;
}

const Group = struct {
    exit: usize,
    tail: usize,
    choices: ?usize = null,
};

fn emit(a: Allocator, nodes: *std.ArrayList(Node), n: Node) !usize {
    try nodes.append(a, n);
    return nodes.items.len - 1;
}

// Compile backwards. Each group remembers its continuation and the already
// compiled alternatives. An inner negative is always recorded before its parent.
pub fn compile(a: Allocator, p: []const u21, opts: Options) !Graph {
    var sets: std.ArrayList(classes.Class) = .empty;
    errdefer for (sets.items) |set| set.deinit();
    const tokens = try tokenize(a, p, opts, &sets);
    var nodes: std.ArrayList(Node) = .empty;
    var groups: std.ArrayList(Group) = .empty;
    var negatives: std.ArrayList(usize) = .empty;
    var run: std.ArrayList(u21) = .empty;
    var current = try emit(a, &nodes, .{ .op = .accept });
    var i = tokens.len;
    while (i > 0) {
        i -= 1;
        const tok = tokens[i];
        switch (tok) {
            .skip => {},
            .literal => {
                const end = i + 1;
                while (i > 0 and tokens[i - 1] == .literal) i -= 1;
                run.clearRetainingCapacity();
                for (tokens[i..end]) |t| try run.append(a, t.literal);
                const chars = try unicode.normalize(a, run.items, opts.normalize);
                var k = chars.len;
                while (k > 0) {
                    k -= 1;
                    current = try emit(a, &nodes, .{ .op = .{ .literal = chars[k] }, .next = current });
                }
            },
            .close => |op| {
                const tail = switch (op) {
                    '!' => 0,
                    '*', '+' => try emit(a, &nodes, .{ .op = .accept }),
                    else => current,
                };
                try groups.append(a, .{ .exit = current, .tail = tail });
                current = tail;
            },
            .bar => {
                const g = &groups.items[groups.items.len - 1];
                g.choices = if (g.choices) |prev| try emit(a, &nodes, .{ .op = .{ .split = prev }, .next = current }) else current;
                current = g.tail;
            },
            .open => |op| {
                const g = groups.pop().?;
                if (g.choices) |prev| current = try emit(a, &nodes, .{ .op = .{ .split = prev }, .next = current });
                switch (op) {
                    '!' => {
                        try negatives.append(a, current);
                        current = try emit(a, &nodes, .{ .op = .{ .negative = negatives.items.len - 1 }, .next = g.exit });
                    },
                    '*', '+' => {
                        nodes.items[g.tail] = .{ .op = .{ .split = current }, .next = g.exit };
                        if (op == '*') current = g.tail;
                    },
                    '?' => current = try emit(a, &nodes, .{ .op = .{ .split = current }, .next = g.exit }),
                    else => {},
                }
            },
            else => current = try emit(a, &nodes, .{ .op = switch (tok) {
                .any => .any,
                .star => .star,
                .range => |r| .{ .range = r },
                .class => |k| .{ .class = k },
                else => unreachable,
            }, .next = current }),
        }
    }
    return .{ .start = current, .nodes = nodes.items, .classes = sets.items, .negatives = negatives.items };
}
