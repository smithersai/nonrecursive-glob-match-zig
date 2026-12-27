// SPDX-License-Identifier: BlueOak-1.0.0
//! Compiled, single-component glob matching on Unicode scalars.
const std = @import("std");
const Allocator = std.mem.Allocator;
const parser = @import("parser.zig");
const unicode = @import("unicode.zig");
pub const Options = parser.Options;
pub const Form = unicode.Form;

pub const Matcher = struct {
    arena: std.heap.ArenaAllocator,
    graph: parser.Graph,
    options: Options,

    /// The pattern can be freed immediately after construction.
    pub fn init(allocator: Allocator, pattern: []const u8, options: Options) !Matcher {
        try checkSegment(pattern);
        var arena = std.heap.ArenaAllocator.init(allocator);
        errdefer arena.deinit();
        const a = arena.allocator();
        const graph = try parser.compile(a, try unicode.decode(a, pattern), options);
        return .{ .arena = arena, .graph = graph, .options = options };
    }
    pub fn deinit(self: *Matcher) void {
        for (self.graph.classes) |cls| cls.deinit();
        self.arena.deinit();
        self.* = undefined;
    }
    pub fn matches(self: *const Matcher, scratch: Allocator, text: []const u8) !bool {
        try checkSegment(text);
        return self.matchesUnchecked(scratch, text);
    }
    /// Caller has already split the path on '/'.
    pub fn matchesUnchecked(self: *const Matcher, scratch: Allocator, text: []const u8) !bool {
        var arena = std.heap.ArenaAllocator.init(scratch);
        defer arena.deinit();
        const a = arena.allocator();
        const input = try unicode.normalize(a, try unicode.decode(a, text), self.options.normalize);
        const width = input.len + 1;
        const graph = self.graph;
        const cells = try product(graph.nodes.len, width);
        const table_size = try product(try product(graph.negatives.len, width), width);
        if (cells > self.options.max_states or table_size > self.options.max_states - cells) return error.MatchLimit;
        var sim = Simulation{
            .a = a,
            .graph = graph,
            .options = self.options,
            .input = input,
            .seen = try a.alloc(usize, cells),
            .rejected = try a.alloc(bool, table_size),
            .steps = self.options.max_steps,
            .dots = (input.len == 1 or input.len == 2) and std.mem.allEqual(u21, input, '.'),
        };
        @memset(sim.seen, 0);
        @memset(sim.rejected, false);
        for (graph.negatives, 0..) |entry, id| {
            for (0..width) |start| {
                _ = try sim.walk(entry, start, sim.row(id, start));
            }
        }
        return sim.walk(graph.start, 0, null);
    }
};

fn checkSegment(s: []const u8) !void {
    if (std.mem.findScalar(u8, s, '/') != null) return error.PathSeparator;
}

fn product(x: usize, y: usize) !usize {
    return std.math.mul(usize, x, y) catch error.MatchLimit;
}

// Every (instruction, input offset) pair enters the work list at most once
// per walk. A negative extglob needs a complement over all matching spans,
// so evaluate its child at each offset before walking an enclosing graph.
const Simulation = struct {
    a: Allocator,
    graph: parser.Graph,
    options: Options,
    input: []const u21,
    seen: []usize,
    rejected: []bool,
    generation: usize = 0,
    pending: std.ArrayList(usize) = .empty,
    steps: usize,
    dots: bool,

    fn row(self: *Simulation, id: usize, start: usize) []bool {
        const width = self.input.len + 1;
        return self.rejected[(id * width + start) * width ..][0..width];
    }
    fn tick(self: *Simulation) !void {
        if (self.steps == 0) return error.MatchLimit;
        self.steps -= 1;
    }
    fn enqueue(self: *Simulation, pc: usize, i: usize) !void {
        const state = pc * (self.input.len + 1) + i;
        if (self.seen[state] == self.generation) return;
        self.seen[state] = self.generation;
        try self.pending.append(self.a, state);
    }
    fn walk(self: *Simulation, entry: usize, start: usize, ends: ?[]bool) !bool {
        self.generation += 1;
        try self.enqueue(entry, start);
        const n = self.input.len;
        while (self.pending.pop()) |state| {
            try self.tick();
            const i = state % (n + 1);
            const pc = state / (n + 1);
            const node = self.graph.nodes[pc];
            const restricted = ends == null and (self.dots or (!self.options.dot and i == 0 and n > 0 and self.input[0] == '.'));
            switch (node.op) {
                .accept => {
                    if (ends) |out| out[i] = true else if (i == n) return true;
                },
                .split => |other| {
                    try self.enqueue(node.next, i);
                    try self.enqueue(other, i);
                },
                .star => if (!restricted) {
                    try self.enqueue(node.next, i);
                    if (i < n) try self.enqueue(pc, i + 1);
                },
                .negative => |id| {
                    const rejected = self.row(id, i);
                    const end = if (restricted) i else n;
                    for (i..end + 1) |j| {
                        try self.tick();
                        if (!rejected[j]) try self.enqueue(node.next, j);
                    }
                },
                .range => |r| {
                    const min = if (r.width == 0) 1 else r.width;
                    const max = if (r.width == 0) 17 else r.width;
                    if (n - i < min) continue;
                    for (min..@min(n - i, max) + 1) |len| {
                        if (self.steps < len) return error.MatchLimit;
                        self.steps -= len;
                        if (r.accepts(self.input[i..][0..len])) try self.enqueue(node.next, i + len);
                    }
                },
                else => {
                    if (i == n) continue;
                    const c = self.input[i];
                    const ok = switch (node.op) {
                        .literal => |ch| c == ch or (self.options.nocase and unicode.glob_fold(c) == unicode.glob_fold(ch)),
                        .any => !restricted,
                        .class => |id| !restricted and self.graph.classes[id].contains(c),
                        else => unreachable,
                    };
                    if (ok) try self.enqueue(node.next, i + 1);
                },
            }
        }
        return false;
    }
};

test {
    _ = @import("tests.zig");
}
