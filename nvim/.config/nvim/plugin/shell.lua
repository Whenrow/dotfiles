-- :S <cmd> runs <cmd> through the shell. Uses the cwd, or the current
-- buffer's directory when vim.g.odoo_env is true (several repos under one cwd)
local function target_dir()
  local name = vim.api.nvim_buf_get_name(0)
  if vim.g.odoo_env ~= true or name == "" then
    return vim.uv.cwd()
  end
  return vim.fs.dirname(name)
end

vim.api.nvim_create_user_command("S", function(opts)
  local res = vim.system({ vim.o.shell, vim.o.shellcmdflag, opts.args }, { cwd = target_dir(), text = true }):wait()
  local out = vim.trim((res.stdout or "") .. (res.stderr or ""))
  if out ~= "" then
    vim.notify(out, res.code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR)
  elseif res.code ~= 0 then
    vim.notify("exit code " .. res.code, vim.log.levels.ERROR)
  end
end, { nargs = "+", complete = "shellcmd" })
