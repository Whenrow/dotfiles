-- Treesitter-based rename of the symbol under the cursor (current buffer only).
--
-- Uses the `locals` query of the language (scopes / definitions / references)
-- to resolve which definition the identifier under the cursor refers to, then
-- renames every definition/reference resolving to that same definition, so
-- shadowed variables in other scopes are left untouched.
-- If the language has no `locals` query or no definition is found (e.g.
-- attributes, globals from imports), falls back to renaming every node of the
-- same type with the same text in the buffer.
local M = {}

local ts = vim.treesitter

local function capture_kind(name)
    name = name:gsub("^local%.", "")
    if name == "scope" then return "scope" end
    if name == "reference" then return "reference" end
    if name == "definition" or name:match("^definition%.") then return "definition" end
end

-- `#set! definition.function.scope "parent"` style overrides
local function scope_override(metadata, id)
    for _, md in ipairs({ metadata, metadata[id] or {} }) do
        for k, v in pairs(md) do
            if type(k) == "string" and k:match("scope$") and (v == "parent" or v == "global") then
                return v
            end
        end
    end
end

local function range_key(node)
    local sr, sc, er, ec = node:range()
    return table.concat({ sr, sc, er, ec }, ":")
end

--- Containing scopes of `node`, innermost first, always ending with `root`.
local function containing_scopes(node, scopes, root)
    local res = {}
    local cur = node:parent()
    while cur do
        if scopes[cur:id()] then table.insert(res, cur) end
        cur = cur:parent()
    end
    if #res == 0 or res[#res]:id() ~= root:id() then table.insert(res, root) end
    return res
end

local function collect_locals(query, root, bufnr)
    local scopes, defs, refs = {}, {}, {}
    for id, node, metadata in query:iter_captures(root, bufnr) do
        local kind = capture_kind(query.captures[id])
        if kind == "scope" then
            scopes[node:id()] = true
        elseif kind == "definition" then
            table.insert(defs, { node = node, override = scope_override(metadata, id) })
        elseif kind == "reference" then
            table.insert(refs, node)
        end
    end

    -- Attach each definition to the scope it belongs to, indexed by name
    local defs_by_name = {}
    for _, def in ipairs(defs) do
        local chain = containing_scopes(def.node, scopes, root)
        local scope = chain[1]
        if def.override == "parent" then
            scope = chain[2] or root
        elseif def.override == "global" then
            scope = root
        end
        local name = ts.get_node_text(def.node, bufnr)
        defs_by_name[name] = defs_by_name[name] or {}
        table.insert(defs_by_name[name], { node = def.node, scope = scope })
    end
    return scopes, defs_by_name, refs
end

--- Definition node `node` refers to, or nil.
local function resolve(node, bufnr, scopes, defs_by_name, root)
    local candidates = defs_by_name[ts.get_node_text(node, bufnr)]
    if not candidates then return nil end
    for _, scope in ipairs(containing_scopes(node, scopes, root)) do
        for _, def in ipairs(candidates) do
            if def.scope:id() == scope:id() then return def.node end
        end
    end
end

local function locals_targets(node, lang, root, bufnr)
    local ok, query = pcall(ts.query.get, lang, "locals")
    if not ok or not query then return nil end

    local scopes, defs_by_name, refs = collect_locals(query, root, bufnr)
    local target = resolve(node, bufnr, scopes, defs_by_name, root)
    if not target then return nil end

    local name = ts.get_node_text(node, bufnr)
    local candidates = {}
    for _, def in ipairs(defs_by_name[name]) do table.insert(candidates, def.node) end
    for _, ref in ipairs(refs) do
        if ts.get_node_text(ref, bufnr) == name then table.insert(candidates, ref) end
    end

    local seen, result = {}, {}
    for _, cand in ipairs(candidates) do
        local key = range_key(cand)
        if not seen[key] then
            seen[key] = true
            local def = resolve(cand, bufnr, scopes, defs_by_name, root)
            if def and def:id() == target:id() then table.insert(result, cand) end
        end
    end
    return result
end

local function same_text_targets(node, lang, root, bufnr)
    local name = ts.get_node_text(node, bufnr)
    local ok, query = pcall(ts.query.parse, lang,
        ("((%s) @n (#eq? @n %s))"):format(node:type(), vim.json.encode(name)))
    if not ok then return { node } end
    local seen, result = {}, {}
    for _, n in query:iter_captures(root, bufnr) do
        local key = range_key(n)
        if not seen[key] then
            seen[key] = true
            table.insert(result, n)
        end
    end
    return result
end

function M.rename()
    local bufnr = vim.api.nvim_get_current_buf()
    local ok, parser = pcall(ts.get_parser, bufnr)
    if not ok or not parser then
        vim.notify("ts_rename: no treesitter parser for this buffer", vim.log.levels.WARN)
        return
    end
    parser:parse(true)

    local node = ts.get_node({ bufnr = bufnr, ignore_injections = false })
    if not node or node:child_count() > 0 then
        vim.notify("ts_rename: cursor is not on an identifier", vim.log.levels.WARN)
        return
    end

    -- Language tree / root owning the node (handles injected languages)
    local ltree = parser:language_for_range({ node:range() })
    local tree = ltree:tree_for_range({ node:range() }, { ignore_injections = true })
    local root = tree and tree:root() or node:tree():root()
    local lang = ltree:lang()

    local old_name = ts.get_node_text(node, bufnr)
    local targets = locals_targets(node, lang, root, bufnr)
    local scoped = targets ~= nil
    targets = targets or same_text_targets(node, lang, root, bufnr)

    vim.ui.input({ prompt = "New name: ", default = old_name }, function(new_name)
        if not new_name or new_name == "" or new_name == old_name then return end

        -- Apply from the end of the buffer so earlier ranges stay valid
        table.sort(targets, function(a, b)
            local ar, ac = a:start()
            local br, bc = b:start()
            return ar > br or (ar == br and ac > bc)
        end)
        for _, n in ipairs(targets) do
            local sr, sc, er, ec = n:range()
            vim.api.nvim_buf_set_text(bufnr, sr, sc, er, ec, { new_name })
        end
        vim.notify(("Renamed %d occurrence(s) of '%s' -> '%s'%s"):format(
            #targets, old_name, new_name, scoped and "" or " (no scope info, buffer-wide)"))
    end)
end

return M
