local M = {}

function M.open()
  local repo = vim.fn.systemlist({ "git", "rev-parse", "--show-toplevel" })[1]
  if vim.v.shell_error ~= 0 or not repo or repo == "" then
    vim.notify("GitCompare: not in a Git repository", vim.log.levels.ERROR)
    return
  end

  local actions = require("telescope.actions")
  local state = require("telescope.actions.state")
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local make_entry = require("telescope.make_entry")
  local previewers = require("telescope.previewers")
  local conf = require("telescope.config").values

  local function pick_commit(title, on_select, base, mode)
    mode = mode or "commits"
    local commit_entry = make_entry.gen_from_git_commits({})
    local finder, previewer
    if mode == "branches" then
      local results = vim.fn.systemlist({
        "git", "-C", repo, "for-each-ref", "--sort=-committerdate",
        "--format=%(refname)%09%(objectname)%09%(symref)", "refs/heads", "refs/remotes",
      })
      finder = finders.new_table({
        results = results,
        entry_maker = function(line)
          local ref, sha, symref = line:match("^([^\t]+)\t([^\t]+)\t(.*)$")
          if not ref or symref ~= "" then return nil end
          local local_name = ref:match("^refs/heads/(.+)$")
          local display = local_name and "local: " .. local_name
            or "remote: " .. ref:sub(#"refs/remotes/" + 1)
          return { value = sha, ref = ref, display = display, ordinal = display }
        end,
      })
      previewer = previewers.new_termopen_previewer({
        get_command = function(entry)
          return { "git", "-C", repo, "--no-pager", "show", "--format=fuller", entry.value }
        end,
      })
    elseif base then
      local working_tree = "Working tree (current uncommitted changes)"
      local results = vim.fn.systemlist({ "git", "-C", repo, "log", "--pretty=oneline", "--abbrev-commit" })
      table.insert(results, 1, working_tree)
      finder = finders.new_table({
        results = results,
        entry_maker = function(line)
          if line == working_tree then
            return { value = working_tree, display = working_tree, ordinal = working_tree, worktree = true }
          end
          return commit_entry(line)
        end,
      })
      previewer = previewers.new_termopen_previewer({
        get_command = function(entry)
          return { "git", "-C", repo, "--no-pager", "diff", entry.worktree and base or entry.value .. "^!" }
        end,
      })
    else
      finder = finders.new_oneshot_job(
        { "git", "log", "--pretty=oneline", "--abbrev-commit" },
        { cwd = repo, entry_maker = commit_entry }
      )
      previewer = previewers.git_commit_diff_to_parent.new({ cwd = repo })
    end
    pickers.new({ cwd = repo }, {
      prompt_title = title .. " · " .. mode .. "  <C-r> branches · <C-c> commits",
      finder = finder,
      previewer = previewer,
      sorter = conf.file_sorter({}),
      attach_mappings = function(_, map)
        local function switch(next_mode)
          return function(bufnr)
            if mode == next_mode then return end
            actions.close(bufnr)
            vim.schedule(function() pick_commit(title, on_select, base, next_mode) end)
          end
        end
        for _, input_mode in ipairs({ "i", "n" }) do
          map(input_mode, "<C-r>", switch("branches"))
          map(input_mode, "<C-c>", switch("commits"))
        end
        actions.select_default:replace(function(bufnr)
          local selected = state.get_selected_entry()
          if not selected then return end
          local sha = selected.value
          if selected.ref then
            sha = vim.fn.systemlist({ "git", "-C", repo, "rev-parse", "--verify", selected.ref .. "^{commit}" })[1]
            if vim.v.shell_error ~= 0 or not sha or sha == "" then
              vim.notify("GitCompare: branch is no longer available", vim.log.levels.ERROR)
              return
            end
          end
          actions.close(bufnr)
          vim.schedule(function() on_select(sha, selected.worktree) end)
        end)
        return true
      end,
    }):find()
  end

  pick_commit("Select base commit", function(base)
    pick_commit("Select target commit or working tree", function(target, worktree)
      if worktree then
        vim.cmd("DiffviewOpen -C" .. vim.fn.fnameescape(repo) .. " " .. base)
        return
      end
      if base == target or (base:match("^%x+$") and target:match("^%x+$")
        and (base:sub(1, #target) == target or target:sub(1, #base) == base)) then
        vim.notify("GitCompare: select two different commits", vim.log.levels.WARN)
        return
      end
      vim.cmd("DiffviewOpen -C" .. vim.fn.fnameescape(repo) .. " " .. base .. ".." .. target)
    end, base)
  end)
end

return M
