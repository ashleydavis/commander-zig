//
// Describes why a parse stopped early: the exit code the program should exit with, a code naming
// the reason and the message. It is the Zig form of the commander.js `CommanderError`.
//

const std = @import("std");

const assert = std.debug.assert;

//
// The reason a parse stopped. Each matches a commander.js error code; `code_text` returns the
// commander.js string.
//
pub const ErrorCode = enum {
    //
    // An option that no command declares, such as `--colr`.
    //
    unknown_option,

    //
    // A required command-argument was not given.
    //
    missing_argument,

    //
    // An option that needs a value was given last, with no value.
    //
    option_missing_argument,

    //
    // A mandatory option has no value.
    //
    missing_mandatory_option_value,

    //
    // Two options that conflict were both used.
    //
    conflicting_option,

    //
    // A subcommand name that the command does not have.
    //
    unknown_command,

    //
    // More command-arguments than the command declares.
    //
    excess_arguments,

    //
    // A parser or a choices check rejected a value.
    //
    invalid_argument,

    //
    // Help was shown because the user asked for it with the help option.
    //
    help_displayed,

    //
    // The version was shown because the user asked for it with the version option.
    //
    version,

    //
    // Help was shown by `Command.help`: by the help command, or because a command needs a
    // subcommand and none was given.
    //
    help,

    //
    // The program reported its own error with `Command.report_error`.
    //
    @"error",
};

//
// Returns the commander.js string for `code`, such as `commander.unknownOption`, so programs and
// tests written against commander.js codes can compare them.
//
pub fn code_text(code: ErrorCode) []const u8 {
    const text = switch (code) {
        .unknown_option => "commander.unknownOption",
        .missing_argument => "commander.missingArgument",
        .option_missing_argument => "commander.optionMissingArgument",
        .missing_mandatory_option_value => "commander.missingMandatoryOptionValue",
        .conflicting_option => "commander.conflictingOption",
        .unknown_command => "commander.unknownCommand",
        .excess_arguments => "commander.excessArguments",
        .invalid_argument => "commander.invalidArgument",
        .help_displayed => "commander.helpDisplayed",
        .version => "commander.version",
        .help => "commander.help",
        .@"error" => "commander.error",
    };
    assert(std.mem.startsWith(u8, text, "commander."));
    return text;
}

//
// Why a parse stopped early. `Command.parse` stores this on the command that was parsed, as
// `exit_error`, and passes it to the exit callback set with `Command.exit_override`.
//
pub const CommanderError = struct {
    //
    // The code the program should exit with: 0 after help or the version, 1 after an error,
    // unless the program chose another.
    //
    exit_code: u8,

    //
    // The reason the parse stopped.
    //
    code: ErrorCode,

    //
    // The message written to the error output, such as `error: unknown option '--colr'`, or
    // `(outputHelp)` after help, or the version text. Owned by the command that stores it.
    //
    message: []const u8,

    //
    // The program's own code given to `report_error`, such as `my.custom.error`, or null.
    // In commander.js it is the error's `code`.
    //
    custom_code: ?[]const u8 = null,
};

test {
    _ = @import("commander_error.test.zig");
}
