//
// Tests for commander_error.zig.
//

const std = @import("std");
const commander_error = @import("commander_error.zig");

const ErrorCode = commander_error.ErrorCode;

//
// One error code and the string commander.js uses for it.
//
const CodeCase = struct {
    //
    // The code.
    //
    code: ErrorCode,

    //
    // The commander.js `code` property for the same reason, from lib/command.js.
    //
    text: []const u8,
};

//
// Goal: every code returns the exact string commander.js uses, so programs ported from
// commander.js can compare codes.
// Method: check each code against the string from commander.js, and check the table names
// every code so a code added later without a test fails here.
//
test "code_text returns the commander.js string for every code" {
    const cases = [_]CodeCase{
        .{
            .code = .unknown_option,
            .text = "commander.unknownOption",
        },
        .{
            .code = .missing_argument,
            .text = "commander.missingArgument",
        },
        .{
            .code = .option_missing_argument,
            .text = "commander.optionMissingArgument",
        },
        .{
            .code = .missing_mandatory_option_value,
            .text = "commander.missingMandatoryOptionValue",
        },
        .{
            .code = .conflicting_option,
            .text = "commander.conflictingOption",
        },
        .{
            .code = .unknown_command,
            .text = "commander.unknownCommand",
        },
        .{
            .code = .excess_arguments,
            .text = "commander.excessArguments",
        },
        .{
            .code = .invalid_argument,
            .text = "commander.invalidArgument",
        },
        .{
            .code = .help_displayed,
            .text = "commander.helpDisplayed",
        },
        .{
            .code = .version,
            .text = "commander.version",
        },
        .{
            .code = .help,
            .text = "commander.help",
        },
        .{
            .code = .@"error",
            .text = "commander.error",
        },
    };
    try std.testing.expectEqual(std.meta.fields(ErrorCode).len, cases.len);
    for (cases) |case| {
        try std.testing.expectEqualStrings(case.text, commander_error.code_text(case.code));
    }
}

//
// Goal: an error holds its exit code, reason and message as given.
// Method: build the error commander.js gives for an unknown option and read its fields back.
//
test "CommanderError holds the exit code, code and message" {
    const exit_error: commander_error.CommanderError = .{
        .exit_code = 1,
        .code = .unknown_option,
        .message = "error: unknown option '--colr'",
    };
    try std.testing.expectEqual(@as(u8, 1), exit_error.exit_code);
    try std.testing.expectEqual(ErrorCode.unknown_option, exit_error.code);
    try std.testing.expectEqualStrings("error: unknown option '--colr'", exit_error.message);
    try std.testing.expectEqualStrings(
        "commander.unknownOption",
        commander_error.code_text(exit_error.code),
    );
}
