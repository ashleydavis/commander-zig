//
// Tests for suggest_similar.zig.
//

const std = @import("std");
const suggest_similar_module = @import("suggest_similar.zig");

const Allocator = std.mem.Allocator;

//
// One row of the suggestion tables from the commander.js test help.suggestion.test.js: the word
// typed, the known names and the suggestion line expected.
//
const SuggestionCase = struct {
    //
    // The mistyped command or option.
    //
    word: []const u8,

    //
    // The commands or options the program knows.
    //
    candidates: []const []const u8,

    //
    // The whole line `suggest_similar` returns, empty when no name is similar.
    //
    expected: []const u8,
};

//
// The command rows of help.suggestion.test.js, with the reason each row is there.
//
const command_cases = [_]SuggestionCase{
    //
    // None similar.
    //
    .{
        .word = "yyy",
        .candidates = &.{"zzz"},
        .expected = "",
    },
    //
    // One edit away but not similar.
    //
    .{
        .word = "a",
        .candidates = &.{"b"},
        .expected = "",
    },
    //
    // One edit away.
    //
    .{
        .word = "a",
        .candidates = &.{"ab"},
        .expected = "\n(Did you mean ab?)",
    },
    //
    // One-character candidates are never suggested.
    //
    .{
        .word = "ab",
        .candidates = &.{"a"},
        .expected = "",
    },
    //
    // One insertion.
    //
    .{
        .word = "at",
        .candidates = &.{"cat"},
        .expected = "\n(Did you mean cat?)",
    },
    //
    // One deletion.
    //
    .{
        .word = "cat",
        .candidates = &.{"at"},
        .expected = "\n(Did you mean at?)",
    },
    //
    // One substitution.
    //
    .{
        .word = "bat",
        .candidates = &.{"cat"},
        .expected = "\n(Did you mean cat?)",
    },
    //
    // One transposition.
    //
    .{
        .word = "act",
        .candidates = &.{"cat"},
        .expected = "\n(Did you mean cat?)",
    },
    //
    // Two edits away and short.
    //
    .{
        .word = "cxx",
        .candidates = &.{"cat"},
        .expected = "",
    },
    //
    // Two edits away and longer.
    //
    .{
        .word = "caxx",
        .candidates = &.{"cart"},
        .expected = "\n(Did you mean cart?)",
    },
    //
    // Three edits away is similar for a long word.
    //
    .{
        .word = "1234567",
        .candidates = &.{"1234567890"},
        .expected = "\n(Did you mean 1234567890?)",
    },
    //
    // Four edits is too far.
    //
    .{
        .word = "123456",
        .candidates = &.{"1234567890"},
        .expected = "",
    },
    //
    // Equally close candidates are sorted.
    //
    .{
        .word = "xat",
        .candidates = &.{ "rat", "cat", "bat" },
        .expected = "\n(Did you mean one of bat, cat, rat?)",
    },
    //
    // Only the closest of different edit distances.
    //
    .{
        .word = "cart",
        .candidates = &.{ "camb", "cant", "bard" },
        .expected = "\n(Did you mean cant?)",
    },
};

//
// The option rows of help.suggestion.test.js: the command rows with `--` in front of every name.
//
const option_cases = [_]SuggestionCase{
    .{
        .word = "--yyy",
        .candidates = &.{"--zzz"},
        .expected = "",
    },
    .{
        .word = "--a",
        .candidates = &.{"--b"},
        .expected = "",
    },
    .{
        .word = "--a",
        .candidates = &.{"--ab"},
        .expected = "\n(Did you mean --ab?)",
    },
    .{
        .word = "--ab",
        .candidates = &.{"--a"},
        .expected = "",
    },
    .{
        .word = "--at",
        .candidates = &.{"--cat"},
        .expected = "\n(Did you mean --cat?)",
    },
    .{
        .word = "--cat",
        .candidates = &.{"--at"},
        .expected = "\n(Did you mean --at?)",
    },
    .{
        .word = "--bat",
        .candidates = &.{"--cat"},
        .expected = "\n(Did you mean --cat?)",
    },
    .{
        .word = "--act",
        .candidates = &.{"--cat"},
        .expected = "\n(Did you mean --cat?)",
    },
    .{
        .word = "--cxx",
        .candidates = &.{"--cat"},
        .expected = "",
    },
    .{
        .word = "--caxx",
        .candidates = &.{"--cart"},
        .expected = "\n(Did you mean --cart?)",
    },
    .{
        .word = "--1234567",
        .candidates = &.{"--1234567890"},
        .expected = "\n(Did you mean --1234567890?)",
    },
    .{
        .word = "--123456",
        .candidates = &.{"--1234567890"},
        .expected = "",
    },
    .{
        .word = "--xat",
        .candidates = &.{ "--rat", "--cat", "--bat" },
        .expected = "\n(Did you mean one of --bat, --cat, --rat?)",
    },
    .{
        .word = "--cart",
        .candidates = &.{ "--camb", "--cant", "--bard" },
        .expected = "\n(Did you mean --cant?)",
    },
};

//
// Builds the suggestion for `case` and checks it matches, freeing it afterwards.
//
fn expect_suggestion(gpa: Allocator, case: SuggestionCase) !void {
    const suggestion = try suggest_similar_module.suggest_similar(gpa, case.word, case.candidates);
    defer gpa.free(suggestion);

    try std.testing.expectEqualStrings(case.expected, suggestion);
}

//
// Goal: command suggestions match commander.js for every row of its command table.
// Method: run each row of `command_cases` through `suggest_similar`.
//
test "suggest_similar suggests commands as commander.js does" {
    for (command_cases) |case| {
        try expect_suggestion(std.testing.allocator, case);
    }
}

//
// Goal: option suggestions compare names without their dashes and put the dashes back, matching
// commander.js for every row of its option table.
// Method: run each row of `option_cases` through `suggest_similar`.
//
test "suggest_similar suggests options as commander.js does" {
    for (option_cases) |case| {
        try expect_suggestion(std.testing.allocator, case);
    }
}

//
// Goal: no candidates gives no suggestion, and a candidate listed twice is suggested once, as
// commander.js does by putting the candidates in a Set.
// Method: suggest from an empty list and from a list holding the same command twice.
//
test "suggest_similar handles no candidates and duplicates" {
    try expect_suggestion(std.testing.allocator, .{
        .word = "cat",
        .candidates = &.{},
        .expected = "",
    });
    try expect_suggestion(std.testing.allocator, .{
        .word = "bat",
        .candidates = &.{ "cat", "cat", "rat" },
        .expected = "\n(Did you mean one of cat, rat?)",
    });
}

//
// Builds a one-name and a several-name suggestion, for the allocation failure test.
//
fn suggest_one_and_several(gpa: Allocator) !void {
    try expect_suggestion(gpa, option_cases[12]);
    try expect_suggestion(gpa, command_cases[13]);
}

//
// Goal: a failed allocation leaks no memory.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "suggest_similar frees its memory when an allocation fails" {
    try std.testing.checkAllAllocationFailures(
        std.testing.allocator,
        suggest_one_and_several,
        .{},
    );
}

//
// Goal: the distance counts deletions, insertions, substitutions and swaps of neighbours, and
// words whose lengths differ by more than `max_distance` return the longer length at once.
// Method: measure pairs that need each kind of edit and pairs that differ greatly in length.
//
test "edit_distance counts each kind of edit" {
    try std.testing.expectEqual(@as(usize, 0), suggest_similar_module.edit_distance("cat", "cat"));
    try std.testing.expectEqual(@as(usize, 1), suggest_similar_module.edit_distance("cat", "at"));
    try std.testing.expectEqual(@as(usize, 1), suggest_similar_module.edit_distance("at", "cat"));
    try std.testing.expectEqual(@as(usize, 1), suggest_similar_module.edit_distance("bat", "cat"));
    try std.testing.expectEqual(@as(usize, 1), suggest_similar_module.edit_distance("act", "cat"));
    try std.testing.expectEqual(@as(usize, 2), suggest_similar_module.edit_distance("cxx", "cat"));
    try std.testing.expectEqual(@as(usize, 3), suggest_similar_module.edit_distance("", "abc"));
    try std.testing.expectEqual(
        @as(usize, 10),
        suggest_similar_module.edit_distance("123456", "1234567890"),
    );
    try std.testing.expectEqual(
        @as(usize, 10),
        suggest_similar_module.edit_distance("1234567890", "123456"),
    );
}

//
// Goal: words longer than `max_word_length` are compared on their first `max_word_length`
// bytes, so the fixed-size table is never overrun.
// Method: compare two long words that differ only after the limit, and two that differ before it.
//
test "edit_distance compares long words on their first bytes" {
    const prefix = "a" ** suggest_similar_module.max_word_length;
    try std.testing.expectEqual(
        @as(usize, 0),
        suggest_similar_module.edit_distance(prefix ++ "xyz", prefix ++ "q"),
    );
    try std.testing.expectEqual(
        @as(usize, 1),
        suggest_similar_module.edit_distance("b" ++ prefix, prefix),
    );
}

//
// Goal: a candidate counts as a duplicate only when an earlier one has the same text.
// Method: check a name against an empty list, a list without it and a list with it.
//
test "is_duplicate finds earlier equal candidates" {
    try std.testing.expect(!suggest_similar_module.is_duplicate(&.{}, "cat"));
    try std.testing.expect(!suggest_similar_module.is_duplicate(&.{ "bat", "rat" }, "cat"));
    try std.testing.expect(suggest_similar_module.is_duplicate(&.{ "bat", "cat" }, "cat"));
}

//
// Goal: suggestions sort as `localeCompare` sorts them, ignoring case first, as in commander.js.
// Method: order pairs that differ only in case or differ at a letter, and check the order of two
// suggestions with equal distance that byte order would swap, which node gives as
// "(Did you mean one of --bat, --Cat?)".
//
test "is_suggestion_less orders suggestions as localeCompare does" {
    try std.testing.expect(suggest_similar_module.is_suggestion_less({}, "bat", "Cat"));
    try std.testing.expect(!suggest_similar_module.is_suggestion_less({}, "Cat", "bat"));
    try std.testing.expect(suggest_similar_module.is_suggestion_less({}, "cat", "Cat"));
    try std.testing.expect(!suggest_similar_module.is_suggestion_less({}, "cat", "cat"));

    const gpa = std.testing.allocator;
    const suggestion = try suggest_similar_module.suggest_similar(gpa, "--xat", &.{
        "--Cat",
        "--bat",
    });
    defer gpa.free(suggestion);

    try std.testing.expectEqualStrings("\n(Did you mean one of --bat, --Cat?)", suggestion);
}
