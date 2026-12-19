--- Instance registry + focused-instance resolution.
---
--- Rooted in two ideas:
---   1. RunEverywhere's discovery -- find every running Neovim instance by
---      globbing its RPC sockets (each embeds the pid).
---   2. FocusGained tracking -- know which instance is currently focused.
---
--- Combined: a live registry of instances, plus the socket of the instance
--- currently in focus. External tools (e.g. the Stream Deck plugin) read
--- the focused-instance socket to send a command to it.
local M = {}

local DATA_DIR = vim.fn.stdpath("data") .. "/ask-openai"
local FOCUSED_FILE = DATA_DIR .. "/focused.sock"

local function write_file(path, content)
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    local file = io.open(path, "w")
    if file then
        file:write(content)
        file:close()
    end
end

local function read_file(path)
    local file = io.open(path, "r")
    if not file then
        return nil
    end
    local content = file:read("*a")
    file:close()
    return content ~= "" and content or nil
end

--- * idea #2: focus tracking
--- The focused instance writes its socket so external tools can reach it.
local function write_focused()
    -- Headless processes must not claim focus (they have none).
    if vim.fn.has("headless") == 1 then
        return
    end
    local servername = vim.v.servername
    if servername and servername ~= "" then
        write_file(FOCUSED_FILE, servername)
    end
end

--- * idea #1: discovery
--- Find every running Neovim instance's socket. Each path looks like
---   <run-dir>/<something>/nvim.<pid>.0
local function discover_sockets()
    local root = vim.fs.dirname(vim.fn.stdpath("run"))
    return vim.fn.globpath(root, "*/nvim.*.0", false, true)
end

local function pid_from_socket(address)
    return tonumber(address:match("/nvim%.(%d+)%.0$"))
end

--- Return the repo root (~/repos/<host>/<org>/<name>) for a path inside one, else nil.
---@param path string
---@return string?
function M.repo_root(path)
    local home = vim.fn.expand("~")
    return path:match("^(" .. vim.pesc(home) .. "/repos/[^/]+/[^/]+/[^/]+)")
end

--- Return "<org>/<name>" when the path is inside ~/repos/<host>/<org>/<name>, else the path unchanged.
---@param path string
---@return string
function M.shorten_repo_path(path)
    local root = M.repo_root(path)
    if root then
        return root:match("/([^/]+/[^/]+)$")
    end
    return path
end

--- Return file relative to the repo root of cwd, or the file unchanged when it is not in a repo.
---@param cwd string
---@param file string
---@return string
function M.shorten_file_path(cwd, file)
    if file == "" then
        return file
    end
    local root = M.repo_root(cwd)
    if root and (file == root or file:sub(1, #root + 1) == root .. "/") then
        return file:sub(#root + 2)
    end
    return file
end

--- Discover all live instances as { socket, pid }.
function M.discover()
    local instances = {}
    for _, address in ipairs(discover_sockets()) do
        local pid = pid_from_socket(address)
        if pid and vim.uv.kill(pid, 0) == 0 then
            instances[#instances + 1] = { socket = address, pid = pid }
        end
    end
    return instances
end

--- Probe an instance for its working directory and active file.
--- Calls callback(instance, values) on success.
local function probe_instance(instance, callback)
    -- Lua expression run in the target instance (luaeval takes an expression,
    -- not a chunk, so no `return`); returns cwd + active file as an array.
    local lua = "{ vim.fn.getcwd(), vim.api.nvim_buf_get_name(0) }"
    local expression = "json_encode(luaeval(" .. vim.fn.string(lua) .. "))"
    vim.system({ vim.v.progpath, "--server", instance.socket, "--remote-expr", expression },
        { text = true, timeout = 3000 },
        vim.schedule_wrap(function(reply)
            if reply.code ~= 0 then
                callback(instance, nil)
                return
            end
            local ok, values = pcall(vim.json.decode, reply.stdout)
            if ok and type(values) == "table" then
                callback(instance, values)
            else
                callback(instance, nil)
            end
        end))
end

--- The socket of the focused instance; the one external tools should send to.
function M.focused_socket()
    return read_file(FOCUSED_FILE)
end


function M.is_focused(socket)
    return read_file(FOCUSED_FILE) == socket
end

--- * commands
function M.list_instances_command()
    local messages = require("devtools.messages")
    messages.ensure_open_in_new_tab()
    messages.header("Neovim instances")
    local self_pid = vim.fn.getpid()
    local instances = M.discover()
    if #instances == 0 then
        messages.append("No matching instances")
        return
    end

    local headers = { "PID", "Status", "Working directory", "Active file" }
    local row_by_pid = {}

    local function make_row(instance, values)
        local pid = instance.pid
        local cwd = values and values[1] or nil
        local file = values and values[2] or nil
        local is_focused = M.is_focused(instance.socket)
        local is_self = pid == self_pid
        local here = is_self and not is_focused and " (here)" or ""
        local marks = {}
        if is_focused then marks[#marks + 1] = "focused" end
        local mark = table.concat(marks, ", ")
        return {
            tostring(pid) .. here,
            mark ~= "" and mark or "",
            values and cwd and M.shorten_repo_path(cwd) or "",
            values and file ~= nil and M.shorten_file_path(cwd, file) or "",
        }
    end

    local function build_table()
        local rows = {}
        for _, instance in ipairs(instances) do
            local row = row_by_pid[instance.pid]
            if row == nil then
                -- placeholder while the probe is in flight
                row = make_row(instance, nil)
            end
            table.insert(rows, row)
        end
        return { headers = headers, rows = rows }
    end

    local offsets = messages.append_table(build_table())

    for _, instance in ipairs(instances) do
        probe_instance(instance, function(_, values)
            row_by_pid[instance.pid] = make_row(instance, values)
            local updated = messages.update_table(offsets, build_table())
            if updated ~= nil then
                offsets = updated
            end
        end)
    end
end

function M.setup()
    if M._setup_done then
        return
    end
    M._setup_done = true

    -- idea #2: track the focused instance.
    vim.api.nvim_create_autocmd({ "FocusGained", "VimEnter" }, {
        callback = write_focused,
    })

    -- On exit, clear the focus file only if it still points at this instance —
    -- consumers use a missing file as "no focused instance".
    vim.api.nvim_create_autocmd("VimLeavePre", {
        callback = function()
            local servername = vim.v.servername
            if not servername or servername == "" then
                return
            end
            if read_file(FOCUSED_FILE) == servername then
                os.remove(FOCUSED_FILE)
            end
        end,
    })

    vim.api.nvim_create_user_command("Instances", M.list_instances_command, {
        nargs = 0,
        desc = "List running Neovim instances",
    })
end

return M
