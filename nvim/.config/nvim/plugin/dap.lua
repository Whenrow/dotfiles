local dap = require("dap")
local dap_view = require("dap-view")
dap_view.setup({
    auto_toggle = true,
    windows = {
        size = 0.25,
        position = "below",
        terminal = {
            size = 0.5,
            position = "left",
            -- List of debug adapters for which the terminal should be ALWAYS hidden
            hide = {},
        },
    },
    switchbuf = 'uselast',
})
local wutils = require("whenrow.utils")
require("dap-python").setup(os.getenv('HOME') .. '/.pyenv/shims/python')
dap.set_log_level('TRACE')

-- Optional: Set a specific path for the log file
-- By default, it's often in stdpath('cache')/dap.log
if vim.g.odoo_env then
    --- List all module names (directories) found in the `--addons-path` values
    local function list_addons_modules(addons_path, cwd)
        local value = addons_path:match('^%-%-addons%-path=(.+)$') or ''
        local seen = {}
        local modules = {}
        for _, dir in ipairs(vim.split(value, ',', { plain = true })) do
            dir = vim.trim(dir)
            if dir ~= '' then
                local abs = dir:sub(1, 1) == '/' and dir or (cwd .. '/' .. dir)
                for _, entry in ipairs(vim.fn.glob(abs .. '/*', false, true)) do
                    if vim.fn.isdirectory(entry) == 1 then
                        local name = vim.fs.basename(entry)
                        if not seen[name] then
                            seen[name] = true
                            table.insert(modules, name)
                        end
                    end
                end
            end
        end
        table.sort(modules)
        return modules
    end
    dap.adapters.python = function(cb, config)
        local command = os.getenv('HOME') .. '/.pyenv/shims/python'
        local path = config.path or '--addons-path=addons,../enterprise'
        local cwd = os.getenv('HOME') .. '/src/odoo'
        local port = (config.connect or config).port or 5678
        local host = (config.connect or config).host or '127.0.0.1'
        local default_args = {'-m', 'debugpy', '--listen', port, 'odoo-bin', path, '-d', 'test'}
        if config.request == 'attach' then
            cb({
                type = 'server',
                port = assert(port, '`connect.port` is required for a python `attach` configuration'),
                host = host,
                options = {
                    source_filetype = 'python',
                },
                executable= {
                    command = command,
                    args = default_args,
                    cwd = cwd,
                },
            })
        end
        if config.request == 'launch' then
            local args = {'-m', 'debugpy.adapter'}
            cb({
                type = 'executable',
                options = {
                    source_filetype = 'python',
                    cwd = config.cwd or os.getenv('HOME') .. '/src/odoo',
                },
                command = command,
                args = args,
                enrich_config = function(old_config, on_config)
                    local test
                    local class
                    local final_config = vim.deepcopy(old_config)
                    local db = vim.b.gitsigns_head
                    local additional_args = {path, '--dev=xml', '-d', db}
                    local function current_module()
                        local file_path = vim.fn.expand('%:p')
                        if file_path:find('odoo/addons/') then
                            return vim.split(file_path, '/')[7]
                        end
                        return vim.split(file_path, '/')[6]
                    end
                    if vim.g.odoo_update then
                        table.insert(additional_args, '-u')
                        table.insert(additional_args, current_module())
                    end
                    if old_config.install then
                        -- install = true -> module of the current file
                        -- install = "module_name" -> explicit module
                        local module = old_config.install
                        if type(module) ~= 'string' then
                            module = current_module()
                        end
                        if module and module ~= '' then
                            table.insert(additional_args, '-i')
                            table.insert(additional_args, module)
                        end
                    end
                    if old_config.current_test then
                        test = wutils.get_current_parent_name("function_definition")
                        if test then
                            vim.cmd("normal! mT")
                            -- update module
                            table.insert(additional_args, '--test-tags')
                            table.insert(additional_args, '.' .. test)
                        end
                    end
                    if old_config.current_class then
                        class = wutils.get_current_parent_name("class_definition")
                        if class then
                            vim.cmd("normal! mT")
                            table.insert(additional_args, '--test-tags')
                            table.insert(additional_args, ':' .. class)
                        end
                    end
                    if old_config.edit then
                        args = vim.fn.input("additionall args: ")
                        if args ~= '' then
                            table.insert(additional_args, args)
                        end
                    end
                    local function finalize()
                        final_config.args = additional_args
                        on_config(final_config)
                        vim.notify('args: ' .. vim.inspect(final_config.args))
                    end
                    if old_config.install_picker then
                        -- install_picker = true -> fzf-lua multi-select picker of modules to
                        -- install (`-i mod1,mod2 --stop-after-init`, server exits after init)
                        local modules = list_addons_modules(path, cwd)
                        if #modules == 0 then
                            vim.notify('No modules found in ' .. path, vim.log.levels.WARN)
                            finalize()
                            return
                        end
                        require('fzf-lua').fzf_exec(modules, {
                            prompt = 'Install modules > ',
                            fzf_opts = { ['--multi'] = true },
                            actions = {
                                ['default'] = function(selected)
                                    if selected and #selected > 0 then
                                        table.insert(additional_args, '--stop-after-init')
                                        table.insert(additional_args, '-i')
                                        table.insert(additional_args, table.concat(selected, ','))
                                    end
                                    finalize()
                                end,
                                ['esc'] = function() finalize() end,
                                ['ctrl-c'] = function() finalize() end,
                            },
                        })
                        return
                    end
                    finalize()
                end;
            })
        end
    end
end

local path = '--addons-path=addons,../enterprise'
local db = vim.b.gitsigns_head
local odoo_config = {
    {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin',
        args = {path, '-d', db},
        name = "Odoo server",
        console = "integratedTerminal",
    }, {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin',
        args = {path, '-d', db},
        install = true,
        name = "Odoo server (install module)",
        console = "integratedTerminal",
    }, {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin',
        args = {path, '-d', db},
        install_picker = true,
        name = "Odoo server (install modules)",
        console = "integratedTerminal",
    }, {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin',
        args = {path, '-d', db},
        current_test = true,
        name = "This test",
        console = "integratedTerminal",
    },  {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin',
        args = {path, '-d', db},
        current_class = true,
        name = "This class",
        console = "integratedTerminal",
    },  {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin',
        args = {path, '-d', db},
        edit = true,
        name = "Add additional args",
        console = "integratedTerminal",
    }, {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin shell',
        args = {path, '-d', db},
        name = "Shell file",
        console = "integratedTerminal",
    }, {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin',
        args = {path, '-d', db},
        name = "Odoo server (community only)",
        console = "integratedTerminal",
        path = '--addons-path=addons'
    }, {
        type = 'python',
        request = 'launch',
        program = os.getenv('HOME') .. '/src/odoo/odoo-bin',
        args = {path, '-d', db},
        current_test = true,
        name = "This test (community only",
        console = "integratedTerminal",
    },
}
if vim.g.odoo_env then
    for _, c in ipairs(vim.fn.reverse(odoo_config)) do
         table.insert(dap.configurations.python, 1, c)
    end
end
dap.configurations.javascript = odoo_config
dap.configurations.xml = odoo_config
dap.configurations.lua = {
  {
    type = 'nlua',
    request = 'attach',
    name = "Attach to running Neovim instance",
  }
}

dap.adapters.nlua = function(callback, config)
  callback({ type = 'server', host = config.host or "127.0.0.1", port = config.port or 8086 })
end
vim.keymap.set('n', '<F2>', function() dap.run_to_cursor() end)
vim.keymap.set('n', '<F3>', function()
    if dap.session() == nil then
        vim.cmd.w()
    end
    dap.continue()
end)
vim.keymap.set('n', '<F4>', function() dap.step_over() end)
vim.keymap.set('n', '<F5>', function() dap.step_into({askForTargets=true}) end)
vim.keymap.set('n', '<F6>', function() dap.step_out() end)
vim.keymap.set('n', '<F10>', vim.cmd.DapTerminate)
vim.keymap.set('n', '<Leader>db', function() dap.toggle_breakpoint() end)
vim.keymap.set('n', '<Leader>dB', function() dap.set_breakpoint(vim.fn.input("Breakpoint condition :")) end)
vim.keymap.set('n', '<Leader>deb', function() dap.set_exception_breakpoints() end)
vim.keymap.set('n', '<Leader>dlp', function() dap.set_breakpoint(nil, nil, vim.fn.input('Log point message: ')) end)
vim.keymap.set('n', '<leader>dp', function() return vim.cmd('DapViewJump repl') end)
vim.keymap.set("n", "<Leader>sw", vim.cmd.DapViewWatch)
vim.keymap.set("n", "<Leader>dc", function()
  local widgets = require('dap.ui.widgets')
  widgets.centered_float(widgets.scopes)
end)
vim.keymap.set({"n", "v"}, "<Leader>d?", function()
    dap_view.hover()
end)
vim.keymap.set("n", "<M-j>", function() dap.up() end)
vim.keymap.set("n", "<M-k>", function() dap.down() end)

vim.keymap.set('n', '<leader>dl', function()
  require"osv".launch({port = 8086})
end, { noremap = true })

vim.api.nvim_create_autocmd("FileType", {
  pattern = "dap-float",
  callback = function(ev)
    vim.keymap.set('n', 'q', '<cmd>close!<cr>', { buffer = ev.buf, noremap = true, silent = true })
  end,
})
