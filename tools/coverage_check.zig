//
// Checks that the unit tests run every line kcov counts. `zig build test -Dcoverage=<directory>`
// runs it after kcov merges the reports of the test binaries. It reads the merged Cobertura
// report, prints how many lines of each counted directory the tests run, lists each line no test
// runs and exits with 1 when there is one, so the build fails below 100% line coverage.
//
// Usage: coverage_check <project-root> <coverage-directory> <counted-directory>...
//

const std = @import("std");

const Allocator = std.mem.Allocator;
const assert = std.debug.assert;

//
// The largest report this reads. Reports of the projects that use it are a few megabytes, so
// this leaves room to grow while bounding the memory a broken file can take.
//
const report_size_max: usize = 256 * 1024 * 1024;

//
// Reads the arguments, checks the report and returns the exit code: 0 when the tests run every
// counted line, 1 when they do not or the check cannot be made. The output goes to the standard
// output, which the build shows.
//
pub fn main(init: std.process.Init) !u8 {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    assert(arguments.len > 0);

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    const exit_code = try check_coverage(
        init.gpa,
        init.io,
        arguments[1..],
        &stdout_writer.interface,
    );
    try stdout_writer.interface.flush();
    assert(exit_code <= 1);
    return exit_code;
}

//
// Checks the report under the coverage directory named in `arguments` (the project root, the
// coverage directory, then each counted directory) and writes the result to `output`. Returns
// the exit code for `main`: 0 when the tests run every counted line, 1 otherwise. A report that
// cannot be read also returns 1, with a message on `output` that names the file and the error.
//
pub fn check_coverage(
    gpa: Allocator,
    io: std.Io,
    arguments: []const []const u8,
    output: *std.Io.Writer,
) !u8 {
    if (arguments.len < 3) {
        try output.writeAll(
            "Usage: coverage_check <project-root> <coverage-directory> " ++
                "<counted-directory>...\n",
        );
        return 1;
    }
    const coverage_directory = arguments[1];
    const report_layout: ReportLayout = .{
        .project_root = arguments[0],
        .counted_directories = arguments[2..],
    };

    const report_path = try std.fs.path.join(gpa, &.{
        coverage_directory,
        "merged/kcov-merged/cobertura.xml",
    });
    defer gpa.free(report_path);

    var report_lines = read_report(gpa, io, report_path, report_layout) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {
            try output.print("Could not read the kcov report {s}: {s}.\n", .{
                report_path,
                @errorName(err),
            });
            return 1;
        },
    };
    defer free_report_lines(gpa, &report_lines);

    const index_path = try std.fs.path.join(gpa, &.{
        coverage_directory,
        "merged/kcov-merged/index.html",
    });
    defer gpa.free(index_path);

    const is_complete = try print_coverage(
        output,
        &report_lines,
        report_layout.counted_directories,
        index_path,
    );
    if (is_complete) {
        return 0;
    }
    return 1;
}

//
// Whether one line of a counted file is run, and which counted directory holds the file.
//
pub const LineState = struct {
    //
    // The index in the counted directories of the directory that holds the file.
    //
    directory_index: u32,

    //
    // Whether any entry of the report for this line has a hit.
    //
    is_run: bool,
};

//
// Each counted line, keyed by `<path>:<line>` with the path relative to the project root, in the
// order the report first lists them. The keys are owned; free the map with `free_report_lines`.
//
pub const ReportLines = std.StringArrayHashMapUnmanaged(LineState);

//
// Frees each key of `report_lines` and the map itself.
//
pub fn free_report_lines(gpa: Allocator, report_lines: *ReportLines) void {
    for (report_lines.keys()) |key| {
        gpa.free(key);
    }
    report_lines.deinit(gpa);
}

//
// Where the files a report names sit in the project.
//
pub const ReportLayout = struct {
    //
    // The absolute path of the project root, without a trailing slash. The report's sources are
    // absolute, and the paths this prints are relative to the root.
    //
    project_root: []const u8,

    //
    // The directories, relative to the project root, whose lines are counted, such as `src`.
    //
    counted_directories: []const []const u8,
};

//
// Reads the Cobertura report at `report_path` and returns its lines as `read_report_lines`
// does, for `check_coverage` to print. The caller owns the result and frees it with
// `free_report_lines`.
//
pub fn read_report(
    gpa: Allocator,
    io: std.Io,
    report_path: []const u8,
    report_layout: ReportLayout,
) !ReportLines {
    const report_text = try std.Io.Dir.cwd().readFileAlloc(
        io,
        report_path,
        gpa,
        .limited(report_size_max),
    );
    defer gpa.free(report_text);

    return read_report_lines(gpa, report_text, report_layout);
}

//
// Reads every `<line>` entry of the Cobertura report `report_text` into one state for each line
// of each file, for `print_coverage` to count and list. kcov writes one element per text line, so
// this reads the report a text line at a time. kcov can list one line more than once, once for
// each block of machine code it has; the line is run when any entry has a hit. Returns
// `error.FileOutsideCountedDirectories` when a file maps to no counted directory. The caller owns
// the result and frees it with `free_report_lines`.
//
pub fn read_report_lines(
    gpa: Allocator,
    report_text: []const u8,
    report_layout: ReportLayout,
) !ReportLines {
    var sources: std.ArrayList([]const u8) = .empty;
    defer sources.deinit(gpa);

    var report_lines: ReportLines = .empty;
    errdefer free_report_lines(gpa, &report_lines);

    //
    // The file of the `<class>` the lines that follow belong to.
    //
    var class_file: ?ProjectFile = null;
    defer {
        if (class_file) |file| {
            gpa.free(file.path);
        }
    }
    var text_lines = std.mem.splitScalar(u8, report_text, '\n');
    while (text_lines.next()) |text_line| {
        const element = std.mem.trim(u8, text_line, " \t\r");
        if (std.mem.startsWith(u8, element, "<source>")) {
            try sources.append(gpa, try element_text(element, "source"));
        }
        if (std.mem.startsWith(u8, element, "<class ")) {
            if (class_file) |file| {
                gpa.free(file.path);
                class_file = null;
            }
            class_file = try project_path(
                gpa,
                report_layout,
                sources.items,
                try attribute_value(element, "filename"),
            );
        }
        if (std.mem.startsWith(u8, element, "<line ")) {
            const line_number = try attribute_value(element, "number");
            const hit_count = try attribute_value(element, "hits");
            const file = class_file orelse return error.LineOutsideClass;
            try add_report_line(gpa, &report_lines, .{
                .file_path = file.path,
                .line_number = try std.fmt.parseInt(u32, line_number, 10),
                .hit_count = try std.fmt.parseInt(u64, hit_count, 10),
                .directory_index = file.directory_index,
            });
        }
    }
    return report_lines;
}

//
// One `<line>` entry of the report, with the file it belongs to.
//
pub const ReportLine = struct {
    //
    // The file's path relative to the project root.
    //
    file_path: []const u8,

    //
    // The line number in the file.
    //
    line_number: u32,

    //
    // How many times the tests ran the line's code.
    //
    hit_count: u64,

    //
    // The index in the counted directories of the directory that holds the file.
    //
    directory_index: u32,
};

//
// Adds `report_line` to `report_lines`, or marks the line run when it is already there and this
// entry has a hit, so `read_report_lines` keeps one state for each line however often kcov
// lists it.
//
pub fn add_report_line(
    gpa: Allocator,
    report_lines: *ReportLines,
    report_line: ReportLine,
) !void {
    const key = try std.fmt.allocPrint(gpa, "{s}:{d}", .{
        report_line.file_path,
        report_line.line_number,
    });
    const entry = report_lines.getOrPut(gpa, key) catch |err| {
        gpa.free(key);
        return err;
    };
    if (entry.found_existing) {
        gpa.free(key);
        assert(entry.value_ptr.directory_index == report_line.directory_index);
        if (report_line.hit_count > 0) {
            entry.value_ptr.is_run = true;
        }
    } else {
        entry.value_ptr.* = .{
            .directory_index = report_line.directory_index,
            .is_run = report_line.hit_count > 0,
        };
    }
}

//
// A file's path relative to the project root and the counted directory that holds it.
//
pub const ProjectFile = struct {
    //
    // The path relative to the project root, owned by the caller.
    //
    path: []u8,

    //
    // The index in the counted directories of the directory that holds the file.
    //
    directory_index: u32,
};

//
// Returns the path, relative to the project root, of `filename`, the file a `<class>` names, with
// the counted directory that holds it. A file name is relative to one of `sources`, so this joins
// it to each source under the project root in turn and takes the first path in a counted
// directory. Returns `error.FileOutsideCountedDirectories` when no source gives one. The caller
// owns the returned path.
//
pub fn project_path(
    gpa: Allocator,
    report_layout: ReportLayout,
    sources: []const []const u8,
    filename: []const u8,
) !ProjectFile {
    assert(report_layout.counted_directories.len > 0);
    assert(report_layout.project_root.len > 0);
    for (sources) |source| {
        if (std.mem.startsWith(u8, source, report_layout.project_root)) {
            //
            // kcov ends each source with a slash, so a source under the project root, or the
            // root itself, goes on with one. A sibling such as `<project-root>-old/` does not.
            //
            const source_relative = source[report_layout.project_root.len..];
            if (std.mem.startsWith(u8, source_relative, "/")) {
                const path = try std.fs.path.join(gpa, &.{
                    std.mem.trim(u8, source_relative, "/"),
                    filename,
                });
                const directory_index = counted_directory_index(
                    path,
                    report_layout.counted_directories,
                );
                if (directory_index) |index| {
                    return .{
                        .path = path,
                        .directory_index = index,
                    };
                }
                gpa.free(path);
            }
        }
    }
    return error.FileOutsideCountedDirectories;
}

//
// Returns the index of the counted directory that holds `path`, relative to the project root,
// or null when none does, so `project_path` can tell which source a file name belongs to.
//
pub fn counted_directory_index(path: []const u8, counted_directories: []const []const u8) ?u32 {
    for (counted_directories, 0..) |directory, directory_index| {
        assert(directory.len > 0);
        if (std.mem.startsWith(u8, path, directory)) {
            if (path.len > directory.len) {
                if (path[directory.len] == '/') {
                    return @intCast(directory_index);
                }
            }
        }
    }
    return null;
}

//
// Returns the value of the attribute `name` in `element`, the text of one XML start tag, such as
// `report.zig` for `filename` in `<class filename="report.zig">`. Returns
// `error.MissingAttribute` when the element has no such attribute.
//
pub fn attribute_value(element: []const u8, comptime name: []const u8) ![]const u8 {
    const prefix = " " ++ name ++ "=\"";
    const start = (std.mem.find(u8, element, prefix) orelse return error.MissingAttribute) +
        prefix.len;
    const end = std.mem.findScalarPos(u8, element, start, '"') orelse
        return error.MissingAttribute;
    assert(start <= end);
    return element[start..end];
}

//
// Returns the text inside `element`, a whole XML element on one text line, such as
// `/project/` for `<source>/project/</source>`. Returns `error.MissingEndTag` when the line has
// no end tag.
//
pub fn element_text(element: []const u8, comptime name: []const u8) ![]const u8 {
    const start_tag = "<" ++ name ++ ">";
    const end_tag = "</" ++ name ++ ">";
    assert(std.mem.startsWith(u8, element, start_tag));
    const end = std.mem.find(u8, element, end_tag) orelse return error.MissingEndTag;
    assert(end >= start_tag.len);
    return element[start_tag.len..end];
}

//
// Writes to `output` the number of lines of each counted directory the tests run, each line no
// test runs and the path of the HTML report, `index_path`. Returns whether the tests run every
// line; a report with no lines returns false, since kcov then counted no code.
//
pub fn print_coverage(
    output: *std.Io.Writer,
    report_lines: *const ReportLines,
    counted_directories: []const []const u8,
    index_path: []const u8,
) !bool {
    var run_count_total: u32 = 0;
    for (counted_directories, 0..) |directory, directory_index| {
        var line_count: u32 = 0;
        var run_count: u32 = 0;
        for (report_lines.values()) |line_state| {
            if (line_state.directory_index == directory_index) {
                line_count += 1;
                if (line_state.is_run) {
                    run_count += 1;
                }
            }
        }
        assert(run_count <= line_count);
        run_count_total += run_count;
        try output.print("Lines of {s}/ run by the unit tests: {d} of {d}.\n", .{
            directory,
            run_count,
            line_count,
        });
    }
    const is_complete = run_count_total == report_lines.count();
    if (!is_complete) {
        try output.writeAll("Lines no test runs:\n");
        for (report_lines.keys(), report_lines.values()) |key, line_state| {
            if (!line_state.is_run) {
                try output.print("  {s}\n", .{key});
            }
        }
    }
    try output.print("Report: {s}\n", .{index_path});
    if (report_lines.count() == 0) {
        try output.writeAll("The report lists no lines, so kcov counted no code.\n");
        return false;
    }
    return is_complete;
}

test {
    _ = @import("coverage_check.test.zig");
}
