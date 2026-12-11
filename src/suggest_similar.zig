//
// Suggests the known option or command a mistyped one was probably meant to be, for the
// "(Did you mean --colour?)" line after an unknown option or unknown command error.
//

const std = @import("std");
const help_module = @import("help.zig");

const Allocator = std.mem.Allocator;
const assert = std.debug.assert;

//
// The largest edit distance that still counts as a likely typo. commander.js uses 3.
//
pub const max_distance: usize = 3;

//
// The longest word compared, so the distance table has a fixed bound. Command line words are far
// shorter; longer words are compared on their first `max_word_length` bytes.
//
pub const max_word_length: usize = 64;

comptime {
    assert(max_distance < max_word_length);
}

//
// Counts the edits (deletions, insertions, substitutions and swaps of neighbours) that turn
// `source` into `target`: the optimal string alignment distance. When the lengths differ by more
// than `max_distance` the words cannot be similar, so the longer length is returned at once.
//
pub fn edit_distance(source_text: []const u8, target_text: []const u8) usize {
    const source = source_text[0..@min(source_text.len, max_word_length)];
    const target = target_text[0..@min(target_text.len, max_word_length)];

    const length_difference = @max(source.len, target.len) - @min(source.len, target.len);
    if (length_difference > max_distance) {
        return @max(source.len, target.len);
    }

    var distances: [max_word_length + 1][max_word_length + 1]usize = undefined;
    for (0..source.len + 1) |source_index| {
        distances[source_index][0] = source_index;
    }
    for (0..target.len + 1) |target_index| {
        distances[0][target_index] = target_index;
    }

    for (1..target.len + 1) |target_index| {
        for (1..source.len + 1) |source_index| {
            var cost: usize = 1;
            if (source[source_index - 1] == target[target_index - 1]) {
                cost = 0;
            }
            const deletion = distances[source_index - 1][target_index] + 1;
            const insertion = distances[source_index][target_index - 1] + 1;
            const substitution = distances[source_index - 1][target_index - 1] + cost;
            var best = @min(deletion, @min(insertion, substitution));
            if (source_index > 1) {
                if (target_index > 1) {
                    const is_swapped_pair =
                        source[source_index - 1] == target[target_index - 2] and
                        source[source_index - 2] == target[target_index - 1];
                    if (is_swapped_pair) {
                        best = @min(best, distances[source_index - 2][target_index - 2] + 1);
                    }
                }
            }
            distances[source_index][target_index] = best;
        }
    }

    const result = distances[source.len][target.len];
    assert(result <= @max(source.len, target.len));
    return result;
}

//
// Builds the suggestion line for a mistyped `word`, choosing from `candidates`: the candidates
// with the smallest edit distance that are also more than 40% similar. Long options (`--name`)
// are compared without their dashes. Returns `\n(Did you mean X?)`, `\n(Did you mean one of X,
// Y?)` or an empty string, owned by the caller.
//
pub fn suggest_similar(
    gpa: Allocator,
    word: []const u8,
    candidates: []const []const u8,
) Allocator.Error![]u8 {
    const is_searching_options = std.mem.startsWith(u8, word, "--");
    var search_word = word;
    if (is_searching_options) {
        search_word = word[2..];
    }

    var similar: std.ArrayList([]const u8) = .empty;
    defer similar.deinit(gpa);

    var best_distance = max_distance;
    for (candidates, 0..) |candidate_flag, candidate_index| {
        if (is_duplicate(candidates[0..candidate_index], candidate_flag)) {
            continue;
        }
        var candidate = candidate_flag;
        if (is_searching_options) {
            assert(candidate.len >= 2);
            candidate = candidate[2..];
        }
        if (candidate.len <= 1) {
            continue;
        }
        const distance = edit_distance(search_word, candidate);
        const length = @max(search_word.len, candidate.len);
        const similarity = @as(f64, @floatFromInt(length - distance)) /
            @as(f64, @floatFromInt(length));
        if (similarity > 0.4) {
            if (distance < best_distance) {
                best_distance = distance;
                similar.clearRetainingCapacity();
                try similar.append(gpa, candidate);
            } else {
                if (distance == best_distance) {
                    try similar.append(gpa, candidate);
                }
            }
        }
    }

    std.mem.sort([]const u8, similar.items, {}, is_suggestion_less);

    var prefix: []const u8 = "";
    if (is_searching_options) {
        prefix = "--";
    }

    var result: std.Io.Writer.Allocating = .init(gpa);
    errdefer result.deinit();

    if (similar.items.len > 1) {
        result.writer.writeAll("\n(Did you mean one of ") catch return error.OutOfMemory;
        for (similar.items, 0..) |candidate, index| {
            if (index > 0) {
                result.writer.writeAll(", ") catch return error.OutOfMemory;
            }
            result.writer.print("{s}{s}", .{ prefix, candidate }) catch return error.OutOfMemory;
        }
        result.writer.writeAll("?)") catch return error.OutOfMemory;
    } else {
        if (similar.items.len == 1) {
            result.writer.print(
                "\n(Did you mean {s}{s}?)",
                .{ prefix, similar.items[0] },
            ) catch return error.OutOfMemory;
        }
    }
    return result.toOwnedSlice();
}

//
// Returns whether `candidate` already appears in `earlier`, so `suggest_similar` considers each
// candidate once, as commander.js does by putting the candidates in a Set.
//
pub fn is_duplicate(earlier: []const []const u8, candidate: []const u8) bool {
    for (earlier) |earlier_candidate| {
        if (std.mem.eql(u8, earlier_candidate, candidate)) {
            return true;
        }
    }
    return false;
}

//
// Orders two suggestions with `help.compare_locale`, the comparison help sorting uses, as
// commander.js sorts both with `localeCompare`.
//
pub fn is_suggestion_less(context: void, left: []const u8, right: []const u8) bool {
    _ = context;
    return help_module.compare_locale(left, right) == .lt;
}

test {
    _ = @import("suggest_similar.test.zig");
}
