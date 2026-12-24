//
// The package entry: exposes the types and functions a program uses to declare its command line
// and parse it. Import it with `const commander = @import("commander");`.
//

const arg_parser_module = @import("arg_parser.zig");
const argument_module = @import("argument.zig");
const camelcase_module = @import("camelcase.zig");
const command_module = @import("command.zig");
const commander_error_module = @import("commander_error.zig");
const help_module = @import("help.zig");
const option_module = @import("option.zig");
const option_flags_module = @import("option_flags.zig");
const suggest_similar_module = @import("suggest_similar.zig");
const terminal_module = @import("terminal.zig");
const terminal_text_module = @import("terminal_text.zig");
const use_color_module = @import("use_color.zig");
const value_module = @import("value.zig");

pub const Command = command_module.Command;
pub const CommandConfig = command_module.CommandConfig;
pub const Action = command_module.Action;
pub const Hook = command_module.Hook;
pub const HookEvent = command_module.HookEvent;
pub const ExitCallback = command_module.ExitCallback;
pub const EventListener = command_module.EventListener;
pub const Listener = command_module.Listener;
pub const EventArgs = command_module.EventArgs;
pub const CommandEventArgs = command_module.CommandEventArgs;
pub const HelpText = command_module.HelpText;
pub const HelpTextContext = command_module.HelpTextContext;
pub const HelpTextPosition = command_module.HelpTextPosition;
pub const HelpContextOptions = command_module.HelpContextOptions;
pub const HelpOptionSettings = command_module.HelpOptionSettings;
pub const HelpOptionState = command_module.HelpOptionState;
pub const HelpCommandSettings = command_module.HelpCommandSettings;
pub const AddHelpCommandInput = command_module.AddHelpCommandInput;
pub const HelpCallback = command_module.HelpCallback;
pub const ArgumentDescription = command_module.ArgumentDescription;
pub const OutputConfiguration = command_module.OutputConfiguration;
pub const ErrorWriter = command_module.ErrorWriter;
pub const HelpWidthGetter = command_module.HelpWidthGetter;
pub const HasColorsGetter = command_module.HasColorsGetter;
pub const ColorStripper = command_module.ColorStripper;
pub const default_output_error = command_module.default_output_error;
pub const read_terminal_output = command_module.read_terminal_output;
pub const default_get_out_help_width = command_module.default_get_out_help_width;
pub const default_get_err_help_width = command_module.default_get_err_help_width;
pub const default_get_out_has_colors = command_module.default_get_out_has_colors;
pub const default_get_err_has_colors = command_module.default_get_err_has_colors;
pub const default_strip_color = command_module.default_strip_color;
pub const CommandFactory = command_module.CommandFactory;
pub const OptionFactory = command_module.OptionFactory;
pub const ArgumentFactory = command_module.ArgumentFactory;
pub const HelpFactory = command_module.HelpFactory;
pub const default_create_command = command_module.default_create_command;
pub const default_create_option = command_module.default_create_option;
pub const default_create_argument = command_module.default_create_argument;
pub const default_create_help = command_module.default_create_help;
pub const ShowHelpAfterError = command_module.ShowHelpAfterError;
pub const VersionConfig = command_module.VersionConfig;
pub const ParseOptions = command_module.ParseOptions;
pub const ParseFrom = command_module.ParseFrom;
pub const ParsedArguments = command_module.ParsedArguments;
pub const ErrorOptions = command_module.ErrorOptions;
pub const DefinitionError = command_module.DefinitionError;
pub const inert_command = command_module.inert_command;
pub const OptionValueMap = command_module.OptionValueMap;

pub const Option = option_module.Option;
pub const OptionConfig = option_module.OptionConfig;
pub const ImpliedValue = option_module.ImpliedValue;
pub const OptionFlagsError = option_flags_module.OptionFlagsError;

pub const Argument = argument_module.Argument;
pub const ArgumentConfig = argument_module.ArgumentConfig;

pub const ArgParser = arg_parser_module.ArgParser;
pub const ArgParserInput = arg_parser_module.ArgParserInput;
pub const Diagnostic = arg_parser_module.Diagnostic;
pub const parsers = struct {
    pub const integer = arg_parser_module.integer;
    pub const float = arg_parser_module.float;
};

pub const Value = value_module.Value;
pub const ValueSource = value_module.ValueSource;
pub const clone_value = value_module.clone_value;
pub const free_value = value_module.free_value;
pub const append_value = value_module.append_value;
pub const write_number_text = value_module.write_number_text;
pub const write_value_text = value_module.write_value_text;

pub const CommanderError = commander_error_module.CommanderError;
pub const ErrorCode = commander_error_module.ErrorCode;
pub const code_text = commander_error_module.code_text;

pub const Help = help_module.Help;
pub const HelpItem = help_module.HelpItem;
pub const HelpGroups = help_module.HelpGroups;
pub const PrepareContextOptions = help_module.PrepareContextOptions;
pub const FormatItemOptions = help_module.FormatItemOptions;
pub const VisibleOptions = help_module.VisibleOptions;

//
// The default `Help` functions and the functions they are built from, for a program that
// replaces some of them and calls the defaults, as a commander.js `Help` subclass calls `super`.
//
pub const help = help_module;

//
// What the default output functions read about a terminal: its width and whether it shows colour.
//
pub const terminal = terminal_module;

pub const use_color = use_color_module.use_color;
pub const strip_vt_control_characters = terminal_text_module.strip_vt_control_characters;
pub const suggest_similar = suggest_similar_module.suggest_similar;
pub const camelcase = camelcase_module.camelcase;

//
// A command ready to use as the program, as commander.js exports `program` for programs that do
// not make their own `Command`: `const program = &commander.program;`. A program that uses it
// frees it with `commander.program.deinit(gpa)` before it ends.
//
// It is a global because commander.js exports one module-level instance; a program that passes
// its own `Command` down, as the guide does, needs no global.
//
pub var program: Command = .{};

test {
    _ = arg_parser_module;
    _ = argument_module;
    _ = camelcase_module;
    _ = command_module;
    _ = commander_error_module;
    _ = help_module;
    _ = option_module;
    _ = option_flags_module;
    _ = suggest_similar_module;
    _ = terminal_module;
    _ = terminal_text_module;
    _ = use_color_module;
    _ = value_module;
    _ = @import("root.test.zig");
}
