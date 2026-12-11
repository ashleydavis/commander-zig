//
// Tests for root.zig: every declaration of every module compiles, so a mistake in a function no
// other test calls is still caught, and the package exposes the names programs use.
//

const std = @import("std");
const root = @import("root.zig");

//
// Goal: every function in every module and type is analysed by the compiler.
// Method: refer to every declaration of each module and each type with methods.
//
test "every declaration compiles" {
    std.testing.refAllDecls(root);
    std.testing.refAllDecls(@import("arg_parser.zig"));
    std.testing.refAllDecls(@import("argument.zig"));
    std.testing.refAllDecls(@import("camelcase.zig"));
    std.testing.refAllDecls(@import("command.zig"));
    std.testing.refAllDecls(@import("commander_error.zig"));
    std.testing.refAllDecls(@import("help.zig"));
    std.testing.refAllDecls(@import("option.zig"));
    std.testing.refAllDecls(@import("option_flags.zig"));
    std.testing.refAllDecls(@import("suggest_similar.zig"));
    std.testing.refAllDecls(@import("terminal_text.zig"));
    std.testing.refAllDecls(@import("use_color.zig"));
    std.testing.refAllDecls(@import("value.zig"));
    std.testing.refAllDecls(root.Command);
    std.testing.refAllDecls(root.Option);
    std.testing.refAllDecls(root.Argument);
    std.testing.refAllDecls(root.Diagnostic);
    std.testing.refAllDecls(root.ParsedArguments);
    std.testing.refAllDecls(@import("help.zig").VisibleOptions);
}

//
// Goal: the built-in parsers are reachable under `commander.parsers`.
// Method: compare them with the parsers arg_parser.zig defines.
//
test "parsers are exposed" {
    const arg_parser = @import("arg_parser.zig");
    try std.testing.expectEqual(arg_parser.integer.parse_fn, root.parsers.integer.parse_fn);
    try std.testing.expectEqual(arg_parser.float.parse_fn, root.parsers.float.parse_fn);
}
