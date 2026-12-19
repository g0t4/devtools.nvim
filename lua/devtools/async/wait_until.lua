--- Wait until a predicate becomes true, polling every `poll_ms` interval.
--- Counter's `wait` is just this for the special case `count == 0`.
---@param predicate fun(): boolean
---@param opts? { timeout?: number, poll_ms?: number, message?: string }
---@return boolean true when the predicate fired
local function wait_until(predicate, opts)
    opts = opts or {}
    local timeout = opts.timeout or 1000
    local poll_ms = opts.poll_ms or 10
    local message = opts.message or ("condition not met after %d ms"):format(timeout)

    local ok = vim.wait(timeout, predicate, poll_ms)
    assert(ok, message)
    return true
end

return wait_until
