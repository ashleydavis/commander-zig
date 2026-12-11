//
// Tests for camelcase.zig.
//

const std = @import("std");
const camelcase_module = @import("camelcase.zig");

const Allocator = std.mem.Allocator;

//
// Converts `name` and checks the result is `expected`, freeing it afterwards.
//
fn expect_camelcase(gpa: Allocator, name: []const u8, expected: []const u8) !void {
    const result = try camelcase_module.camelcase(gpa, name);
    defer gpa.free(result);

    try std.testing.expectEqualStrings(expected, result);
}

//
// Goal: the letter after each dash is upper-cased and the case of every other letter is kept,
// as in the commander.js test options.camelcase.test.js.
// Method: convert the option names from that test and compare with the property names it
// expects.
//
test "camelcase capitalises words after dashes and keeps other case" {
    const gpa = std.testing.allocator;
    try expect_camelcase(gpa, "my-option", "myOption");
    try expect_camelcase(gpa, "my-oPTION", "myOPTION");
    try expect_camelcase(gpa, "my-OPTION", "myOPTION");
    try expect_camelcase(gpa, "my-special-option", "mySpecialOption");
    try expect_camelcase(gpa, "my-SPECIAL-option", "mySPECIALOption");
    try expect_camelcase(gpa, "Myoption", "Myoption");
}

//
// Goal: a name with no dash comes back as it is, and single-letter names work.
// Method: convert names with no dash, which keep the full-length allocation.
//
test "camelcase returns names without dashes unchanged" {
    const gpa = std.testing.allocator;
    try expect_camelcase(gpa, "pepper", "pepper");
    try expect_camelcase(gpa, "p", "p");
}

//
// Goal: dashes at the start, at the end and in a row are dropped and the next letter, if any, is
// upper-cased.
// Method: convert names with dashes in those places.
//
test "camelcase drops leading, trailing and repeated dashes" {
    const gpa = std.testing.allocator;
    try expect_camelcase(gpa, "-x", "X");
    try expect_camelcase(gpa, "dry--run", "dryRun");
    try expect_camelcase(gpa, "end-", "end");
    try expect_camelcase(gpa, "-", "");
}

//
// Converts a name that shrinks and one that does not, for the allocation failure test.
//
fn convert_names(gpa: Allocator) !void {
    try expect_camelcase(gpa, "dry-run", "dryRun");
    try expect_camelcase(gpa, "pepper", "pepper");
}

//
// Goal: a failed allocation, or a failed shrink of the result, leaks no memory.
// Method: make each allocation of `camelcase` fail in turn; the checker fails on any leak.
//
test "camelcase frees its result when an allocation fails" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, convert_names, .{});
}

//
// Goal: when shrinking the result cannot happen in place and the new, smaller allocation fails,
// the error is returned and the first allocation is freed.
// Method: let the first allocation succeed, fail every resize and the second allocation, then
// check the error and that every byte allocated was freed.
//
test "camelcase frees its result when shrinking it fails" {
    var failing_allocator: std.testing.FailingAllocator = .init(std.testing.allocator, .{
        .fail_index = 1,
        .resize_fail_index = 0,
    });
    const gpa = failing_allocator.allocator();
    try std.testing.expectError(error.OutOfMemory, camelcase_module.camelcase(gpa, "dry-run"));
    try std.testing.expect(failing_allocator.has_induced_failure);
    try std.testing.expectEqual(failing_allocator.allocated_bytes, failing_allocator.freed_bytes);
}

//
// Goal: an empty name gives an empty key, as commander.js gives for the option `--no-`.
// Method: convert an empty name.
//
test "camelcase returns an empty key for an empty name" {
    const result = try camelcase_module.camelcase(std.testing.allocator, "");
    defer std.testing.allocator.free(result);

    try std.testing.expectEqualStrings("", result);
}
