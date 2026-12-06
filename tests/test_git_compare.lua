local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local previous_cwd = vim.fn.getcwd()
local repo = vim.fn.tempname()
local outside = vim.fn.tempname()
local pickers, commands, notifications, finders, select, current_sha
local module_names = {
  "telescope.pickers", "telescope.finders", "telescope.config", "telescope.make_entry",
  "telescope.previewers", "telescope.actions", "telescope.actions.state",
}
local saved_modules, saved_notify

local function choose(sha)
  local before_pickers, before_commands, before_notifications = #pickers, #commands, #notifications
  current_sha = sha
  assert(select.callback, "picker must replace Enter rather than check out")
  select.callback(1)
  assert(vim.wait(200, function()
    return #pickers > before_pickers or #commands > before_commands or #notifications > before_notifications
  end), "selection callback did not run")
end

local T = MiniTest.new_set({
  hooks = {
    pre_once = function()
      vim.fn.mkdir(repo, "p")
      vim.fn.mkdir(outside, "p")
      eq(vim.fn.system({ "git", "-C", repo, "init", "-q" }), "")
      vim.api.nvim_create_user_command("DiffviewOpen", function(args) table.insert(commands, args.args) end, { nargs = "*" })
    end,
    pre_case = function()
      saved_modules, saved_notify = {}, vim.notify
      for _, name in ipairs(module_names) do saved_modules[name] = package.loaded[name] end
      pickers, commands, notifications, finders = {}, {}, {}, {}
      select = { replace = function(self, fn) self.callback = fn end }
      current_sha = nil
      vim.fn.chdir(repo)
      package.loaded["telescope.pickers"] = {
        new = function(opts, spec)
          local picker = { opts = opts, spec = spec }
          function picker:find()
            table.insert(pickers, self)
            self.spec.attach_mappings(1, function() end)
          end
          return picker
        end,
      }
      package.loaded["telescope.finders"] = {
        new_oneshot_job = function(command, opts)
          table.insert(finders, { command = command, cwd = opts.cwd })
          return {}
        end,
        new_table = function(opts)
          return { results = vim.tbl_map(opts.entry_maker, opts.results) }
        end,
      }
      package.loaded["telescope.config"] = { values = { file_sorter = function() return {} end } }
      package.loaded["telescope.make_entry"] = { gen_from_git_commits = function() return function() end end }
      package.loaded["telescope.previewers"] = {
        git_commit_diff_to_parent = { new = function() return {} end },
        new_termopen_previewer = function(opts) return opts end,
      }
      package.loaded["telescope.actions"] = { select_default = select, close = function() end }
      package.loaded["telescope.actions.state"] = {
        get_selected_entry = function()
          return type(current_sha) == "table" and current_sha or current_sha and { value = current_sha }
        end,
      }
      rawset(vim, "notify", function(message, level) table.insert(notifications, { message = message, level = level }) end)
    end,
    post_case = function()
      for _, name in ipairs(module_names) do package.loaded[name] = saved_modules[name] end
      rawset(vim, "notify", saved_notify)
    end,
    post_once = function()
      vim.fn.chdir(previous_cwd)
      vim.fn.delete(repo, "rf")
      vim.fn.delete(outside, "rf")
    end,
  },
})

T["selects base and target without checking out"] = function()
  require("configs.gitCompare").open()
  eq(#pickers, 1)
  assert(pickers[1].spec.prompt_title:find("base"))
  choose("a1b2c3d")
  eq(#pickers, 2)
  assert(pickers[2].spec.prompt_title:find("target"))
  choose("f0e1d2c")
  eq(commands, { "-C" .. repo .. " a1b2c3d..f0e1d2c" })
end

T["compares the base commit to the working tree"] = function()
  require("configs.gitCompare").open()
  choose("a1b2c3d")
  local target_choices = pickers[2].spec.finder.results
  assert(target_choices and target_choices[1].display:find("Working tree"), "working tree should be first")
  eq(pickers[2].spec.previewer.get_command(target_choices[1]),
    { "git", "-C", repo, "--no-pager", "diff", "a1b2c3d" })
  choose(target_choices[1])
  eq(commands, { "-C" .. repo .. " a1b2c3d" })
end

T["cancels before choosing a base"] = function()
  require("configs.gitCompare").open()
  eq(#pickers, 1)
  eq(commands, {})
end

T["cancels before choosing a target"] = function()
  require("configs.gitCompare").open()
  choose("a1b2c3d")
  eq(commands, {})
end

T["does not compare a commit with itself"] = function()
  require("configs.gitCompare").open()
  choose("a1b2c3d")
  choose("a1b2c3d")
  eq(commands, {})
  eq(#notifications, 1)
end

T["uses the original repository after cwd changes"] = function()
  require("configs.gitCompare").open()
  choose("a1b2c3d")
  vim.fn.chdir(outside)
  choose("f0e1d2c")
  eq(commands, { "-C" .. repo .. " a1b2c3d..f0e1d2c" })
  eq(finders[1].cwd, repo)
end

T["rejects directories outside a repository"] = function()
  vim.fn.chdir(outside)
  require("configs.gitCompare").open()
  eq(#pickers, 0)
  eq(#notifications, 1)
  eq(commands, {})
end

return T
