vim.g.copilot_no_tab_map = true

require("sidekick").setup({})

-- Sidekick NES first; otherwise fall back to the copilot.vim inline suggestion.
vim.keymap.set({ "i", "n" }, "<C-y>", function()
  if require("sidekick").nes_jump_or_apply() then
    return
  end
  if vim.fn.mode() == "i" then
    return vim.fn["copilot#Accept"]("\\<CR>")
  end
end,
{
    desc = "Sidekick NES / Copilot accept",
    expr = true,
    replace_keycodes = false,
})

-- require("copilot").setup({
    -- panel = {
    --     enabled = true,
    -- },
    -- suggestion = {
    --     auto_trigger = true,
    --     keymap = {
    --         accept = "<C-y>",
    --         accept_word = false,
    --         accept_line = false,
    --     },
    -- },
    -- fyletypes = {
    --     gitcommit = true,
    -- },
-- })
-- require("supermaven-nvim").setup({
--   keymaps = {
--     accept_suggestion = "<C-y>",
--     clear_suggestion = "<C-]>",
--     accept_word = "<C-j>",
--   },
--   ignore_filetypes = { cpp = true }, -- or { "cpp", }
--   color = {
--     suggestion_color = "#808080",
--     cterm = 244,
--   },
--   log_level = "info", -- set to "off" to disable logging completely
--   disable_inline_completion = false, -- disables inline completion for use with cmp
--   disable_keymaps = false, -- disables built in keymaps for more manual control
--   condition = function()
--     return false
--   end -- condition to check for stopping supermaven, `true` means to stop supermaven when the condition is true.
-- })
