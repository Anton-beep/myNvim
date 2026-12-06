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

  local function pick_commit(title, on_select, base)
    local commit_entry = make_entry.gen_from_git_commits({})
    local finder, previewer
    if base then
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
      prompt_title = title,
      finder = finder,
      previewer = previewer,
      sorter = conf.file_sorter({}),
      attach_mappings = function()
        actions.select_default:replace(function(bufnr)
          local selected = state.get_selected_entry()
          if not selected then return end
          local sha = selected.value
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
      if base == target then
        vim.notify("GitCompare: select two different commits", vim.log.levels.WARN)
        return
      end
      vim.cmd("DiffviewOpen -C" .. vim.fn.fnameescape(repo) .. " " .. base .. ".." .. target)
    end, base)
  end)
end

return M
