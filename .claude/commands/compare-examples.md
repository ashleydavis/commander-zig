---
description: Pick three random examples and show each beside its commander.js original in dark-mode web pages opened in Chrome.
---

Make side-by-side web pages comparing three random examples of this Zig port with the commander.js examples they port, then open them in Chrome. If the human names examples after the command, use those instead of random ones.

1. **Get the commander.js examples.** Take the base commit from the "Base commit" table in `docs/upgrading.md`. Clone `git@github.com:tj/commander.js.git` over SSH into `tmp/commander.js`, or fetch if it is already there. Extract that commit into an empty `tmp/cjs-base` with `git -C tmp/commander.js archive <commit>` piped into `tar -x -C tmp/cjs-base`, so the examples run against the library at the base commit.
2. **Pick three examples.** An example has an original only when its header comment says it is the Zig port of a named commander.js example; the sentence can wrap across comment lines. The name is the file in `tmp/cjs-base/examples`, with its extension when it has one. Take the name from the comment, not from the Zig file name: `custom_help_text.zig` ports `custom-help`. Pick three of those examples at random with `shuf`, leaving out any shown earlier in the conversation.
3. **Choose a command line for each.** Take it from the sample runs in the Zig header comment or the "Try the following" lines of the JavaScript file. Prefer one that shows what the example is about.
4. **Run both and compare.** Run `mise exec -- node tmp/cjs-base/examples/<file> <arguments>` and `mise exec -- zig build run-example-<name> -- <arguments>`. The outputs must be the same apart from the program name (hyphens in JavaScript, underscores in Zig). If anything else differs, report it and do not make the pages.
5. **Write one page per example** to `tmp/side-by-side/<name>.html`, with `tmp/side-by-side/style.css` beside it. Delete pages from an earlier run first. Each page has:
   - a nav bar linking the three pages, a heading with the example's name and one sentence on what it shows, naming both files;
   - two columns: the important part of the JavaScript and of the Zig, copied from the files exactly. Leave out imports, the output setup in `main` and helper functions the reader does not need, and say what was left out;
   - two columns with the command line for each, run from the repository root for Zig;
   - the output, with a note naming any difference in the program name;
   - "What Zig changed": short bullets on each difference between the two snippets and the reason for it. Check every claim against `src/` before writing it.

   Escape `<`, `>` and `&` in code. The pages are in dark mode:

   ```css
   body { background: #0d1117; color: #e6edf3; font-family: system-ui, sans-serif; margin: 2rem; }
   a { color: #58a6ff; }
   nav a { margin-right: 1.5rem; }
   code { background: #161b22; padding: 0.1rem 0.3rem; border-radius: 4px; }
   pre { background: #161b22; color: #e6edf3; padding: 1rem; border-radius: 6px; overflow-x: auto; }
   .columns { display: grid; grid-template-columns: 1fr 1fr; gap: 1.5rem; }
   .run pre { background: #010409; color: #7ee787; }
   ```

6. **Open the pages** together in a new Chrome window: `google-chrome --new-window <page1> <page2> <page3>`.
7. **Report** the three examples and the `zig build run-example-<name> -- <arguments>` command for each.
