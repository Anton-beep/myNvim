local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local previous_cwd = vim.fn.getcwd()
local repo = vim.fn.tempname()
local tracked_file

local function view_open()
  return require("diffview.lib").get_current_view() ~= nil
end

local function open_diffview()
  vim.cmd("DiffviewOpen")
  assert(vim.wait(5000, view_open, 50), "diffview should open")
  return require("diffview.lib").get_current_view()
end

-- the diff buffers are created asynchronously: wait for the changed file to be
-- displayed so closing the view doesn't interrupt a job
local function wait_for_diffed_file(view)
  assert(vim.wait(5000, function()
    local win = view.cur_layout:get_main_win()
    local buf = win.file and win.file.bufnr
    return buf ~= nil
      and vim.api.nvim_buf_is_valid(buf)
      and vim.api.nvim_buf_get_name(buf):find(tracked_file, 1, true) ~= nil
  end, 50), "diffview should show " .. tracked_file)
end

local function press_q()
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("q", true, false, true), "x", false)
end

local function close_with_q()
  eq(vim.fn.maparg("q", "n"), "<Cmd>DiffviewClose<CR>")
  press_q()
  assert(vim.wait(2000, function() return not view_open() end, 50), "q should close the diffview")
end

local function close_leftover_views()
  local lib = require("diffview.lib")
  for i = #lib.views, 1, -1 do
    local view = lib.views[i]
    pcall(function() view:close() end)
    lib.dispose_view(view)
  end
end

local T = MiniTest.new_set({
  hooks = {
    pre_once = function()
      vim.fn.mkdir(repo, "p")
      eq(vim.fn.system({ "git", "-C", repo, "init", "-q" }), "")
      eq(vim.fn.system({ "git", "-C", repo, "fetch", "-q", previous_cwd, "HEAD" }), "")
      eq(vim.fn.system({ "git", "-C", repo, "symbolic-ref", "HEAD", "refs/heads/main" }), "")
      eq(vim.fn.system({ "git", "-C", repo, "reset", "-q", "--hard", "FETCH_HEAD" }), "")
      for _, file in ipairs(vim.fn.systemlist({ "git", "-C", repo, "ls-files" })) do
        -- a lua file keeps filetype-triggered config (LSP installers) quiet
        if file:match("%.lua$") then
          tracked_file = file
          break
        end
      end
      assert(tracked_file, "the config repository should have tracked lua files")
      vim.fn.writefile({ "", "-- working tree change" }, repo .. "/" .. tracked_file, "a")
      vim.fn.chdir(repo)
    end,
    post_once = function()
      vim.fn.chdir(previous_cwd)
      vim.cmd("silent! %bwipeout!")
      -- let pending gitsigns work on the diffed buffers finish before the repo disappears
      vim.wait(200)
      vim.fn.delete(repo, "rf")
    end,
    pre_case = function()
      -- the plugin is lazy (cmd): requiring it triggers the spec's own setup
      require("diffview")
      close_leftover_views()
      vim.fn.chdir(repo)
    end,
    post_case = function()
      close_leftover_views()
      vim.fn.chdir(repo)
    end,
  },
})

T["q closes the diffview from the file panel"] = function()
  wait_for_diffed_file(open_diffview())
  eq(vim.bo.filetype, "DiffviewFiles")
  close_with_q()
end

T["q closes the diffview from a diff window"] = function()
  local view = open_diffview()
  vim.api.nvim_set_current_win(view.cur_layout:get_main_win().id)
  wait_for_diffed_file(view)
  close_with_q()
end

-- DiffviewFileHistory is not exercised through the UI: its panel hits an upstream race where
-- file_safeguard iterates entries before their files are loaded
T["every configured diffview context binds q"] = function()
  local keymaps = require("diffview.config").get_config().keymaps
  for _, group in ipairs({ "view", "file_panel", "file_history_panel" }) do
    local mapped = false
    for _, mapping in ipairs(keymaps[group]) do
      if mapping[2] == "q" and mapping[3] == "<Cmd>DiffviewClose<CR>" then mapped = true end
    end
    assert(mapped, group .. " should bind q to closing the diffview")
  end
end

return T
