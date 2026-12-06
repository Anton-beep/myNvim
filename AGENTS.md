# Verification

After finishing any change to the plugins/config or anything else in this nvim configuration, run `bash scripts/check.sh` and fix problems if any occurred in this check or justify why you cannot fix these problems.

New functionality must have tests in `tests/`. Name files `test_*.lua`; use `MiniTest.new_set()` with named test cases and `MiniTest.expect` assertions, and return the set.

Run all tests from the project root with `nvim --headless '+lua require("mini.test").run()'`. Run one file with `nvim --headless '+lua require("mini.test").run_file("tests/test_example.lua")'`.
