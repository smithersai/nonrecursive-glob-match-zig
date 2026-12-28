# nonrecursive-glob-match-zig

A Zig matcher for one path component, based on
[`@isaacs/nonrecursive-glob-match` 1.1.4](https://www.npmjs.com/package/@isaacs/nonrecursive-glob-match/v/1.1.4).
Use it after splitting a path on `/`. It does not walk directories, expand
braces, or implement the rest of minimatch.

## Run it

Use Zig 0.17.1, a C runtime and the ICU development headers and library
(`libicu-dev` on Ubuntu). The differential test also needs Node.js 22 or
later, Bash, curl, OpenSSL and tar.

```sh
zig build example
zig build test
```

The example prints three lines.

```text
abcay -> false
abcax -> true
aa -> true
```

Import the module as `glob`. The [example](examples/main.zig) is built as
a separate consumer. In an existing Zig build with this package declared
in `build.zig.zon` as `nonrecursive_glob_match`, wire it into the executable.

```zig
const dep = b.dependency("nonrecursive_glob_match", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("glob", dep.module("glob"));
```

```zig
var matcher = try glob.Matcher.init(allocator, "+([[:alpha:]])-#01..12#.zig", .{
    .range_mark = '#',
    .nocase = true,
});
defer matcher.deinit();
const ok = try matcher.matches(allocator, "April-04.ZIG"); // true
```

A matcher owns its compiled pattern. Release it once with `deinit`. Each
match uses the supplied scratch allocator and releases that storage before
returning. ICU manages its own Unicode sets, which are released with the
matcher. A slash in either argument gives `error.PathSeparator`.
`matchesUnchecked` skips the input slash check for callers that already
split a path. Invalid UTF-8 gives `error.InvalidUtf8`.

## Matching rules

- `*` matches zero or more scalars. `?` matches one. Backslashes quote
  metacharacters. Bracket expressions accept ranges, inverted classes and
  POSIX names such as `[[:alpha:]]`.
- `@(a|b)`, `?(...)`, `*(...)`, `+(...)` and `!(...)` support nested
  alternatives. Set `.noext = true` to disable extended groups.
- A leading dot needs a literal dot unless `.dot = true`. Wildcards never
  consume the reserved components `.` and `..`.
- `.nocase = true` uses Unicode case folding. Choose `.normalize = .nfc`,
  `.nfd`, `.nfkc` or `.nfkd` to normalize literal runs and input.
  Normalization defaults to `.none`. A normalized literal cannot become
  new pattern syntax. Unicode properties depend on the installed ICU
  version. Zig accepts valid UTF-8, not isolated JavaScript surrogates.
- `.range_mark` is an optional scalar delimiter for numeric intervals.
  Signed, descending and zero-padded intervals use JavaScript safe integer
  bounds. They are checked directly without enumerating numbers.

## Cost and verification

The compiler uses explicit group stacks. The evaluator tracks graph nodes
and input offsets in a work list. With *m* nodes and *n* input scalars the
visited table uses *m × (n + 1)* cells. Each negative group adds
*(n + 1)²* booleans to remember which spans its child accepts. There is no
recursive backtracking. `max_states` defaults to 16,777,216 cells and
`max_steps` to 67,108,864 evaluation steps. Exceeding either returns
`error.MatchLimit`. These are native evaluation limits. They do not cap
pattern parsing, ICU allocation or input decoding.

The unit tests check every ordered pair of ten pattern fragments on all 121 words of up to four scalars over `a`, `b` and `😀`. An independent model tries every split of the word. Run `zig build test --fuzz=100K -Doptimize=ReleaseSafe` for longer compositions. The suite also calls the ICU bridge directly to verify failure and reuse after an invalid request. Zig 0.17.1 and Clang emit incompatible coverage tables. The fuzz run instruments the Zig code and links the same ICU bridge as a separate static library. Check the fuzzing report for a positive run count.

With Lean 4.35.0 on the path, `zig build test-model` checks [the span model](test/Spans.lean) and compares 9,828 cases of nested negative groups with Zig. The proofs show that distinct table entries have distinct in-bounds indices and that complementing an unrestricted row twice recovers every valid endpoint. They assume the checked table size fits in memory. Dot restrictions and normalization are outside this model.

Run `bash test/differential.sh` to compare checked and unchecked matches
with the published JavaScript implementation. The script verifies the
npm tarball against the SHA-512 integrity pinned by
[Smithers](https://github.com/smithersai/smithers/blob/66d00faf1bd7aa02e6fa14d28d808d1aa5c71f82/pnpm-lock.yaml#L10746-L10747).
It generates fixtures in a temporary directory, including fixed-seed
combinations. The native API does not expose the JavaScript graph printer.

## License

Based on the matcher by Isaac Z. Schlueter. The original and this port
use the [Blue Oak Model License 1.0.0](LICENSE.md). ICU is a system
dependency and is not redistributed here.
