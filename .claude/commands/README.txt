Claude Code commands for this repository.

upgrade-commander
    Brings the Zig port up to date with the newest commander.js. It reads the
    base commit from docs/upgrading.md, ports every commander.js change made
    since then, runs the tests, the examples build and the coverage run, and
    then writes the new base commit into docs/upgrading.md.

    Use it from the root of this repository in Claude Code:

        /upgrade-commander

compare-examples
    Picks three random examples and makes a dark-mode web page for each,
    showing the important code of the commander.js example beside the Zig
    example, the command line that runs each, their output and what Zig
    changed. It checks that both print the same output, then opens the
    pages in a new Chrome window.

    Use it from the root of this repository in Claude Code, optionally
    naming the examples to compare:

        /compare-examples
        /compare-examples options_common hook
