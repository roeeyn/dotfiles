-- bujo.page — a task's details live in a linked page, the daily note stays
-- an index of one-liners.
--
-- The link is a SHORT trailing `[[token]]` on the task line, because Neovim
-- wraps on raw columns even under conceal (neovim/neovim#14409):
--   * a task naming a ticket → `[[ABC-12]]`, page `notes/ABC-12 <name>.md`
--     (bujo.links.note_path resolves the key by filename prefix, so the line
--     stays short while the filename says what the page is about);
--   * any other task → `[[<name>]]`, page `notes/<name>.md`.
-- The token lives in the raw line so it survives migration, which copies
-- lines verbatim and nothing else.
--
-- Promote moves the task's notes and finished/irrelevant subtasks (with
-- their subtrees) to the end of the page, and keeps open `- [ ]` subtasks in
-- the daily note so they still migrate and still show in <leader>ft — even
-- one nested under a finished subtask stays (re-indented under the task),
-- mirroring migration, which carries such a task as its own root. The
-- block is migrate.lua's (M.block_end), so promote moves exactly what
-- migration would otherwise carry forward every day.
--
-- gx/<leader>o are untouched: <CR> is the page key (enter, or offer to
-- promote), <C-o> is the way back (the jumplist :edit already records).

local links = require 'bujo.links'
local migrate = require 'bujo.migrate'

local M = {}

M.config = {
    -- bujo.setup() overrides this with its own root.
    root = vim.fs.normalize(vim.env.BUJO_NOTES_DIR or '~/notes'),
    -- Words kept by suggest_name() after refs and punctuation are dropped.
    suggest_words = 4,
}

local function indent_width(line)
    return #line:match '^[ \t]*'
end

local function is_task(line)
    return line:match '^%s*%- %[.%]' ~= nil
end

local function is_open_task(line)
    return line:match '^%s*%- %[ %]' ~= nil
end

--- The page token of a task line: its last wikilink (a task may also carry
--- @-inserted links to other notes earlier in its text), or nil.
function M.token(line)
    if not is_task(line) then
        return nil
    end
    local last
    for _, r in ipairs(links.refs(line)) do
        if r.kind == 'note' then
            last = r.ref
        end
    end
    return last
end

--- First Jira key on the line (outside `[[...]]`), or nil.
function M.ticket(line)
    for _, r in ipairs(links.refs(line)) do
        if r.kind == 'jira' then
            return r.ref
        end
    end
end

-- Characters that would break a filename or a `[[wikilink]]`.
local function clean(name)
    return vim.trim((name:gsub('[%[%]|#/\\:]', ''):gsub('%s+', ' ')))
end

--- Default page name for a task line: `<KEY> <first words>` when it names a
--- ticket, else just the first words. Refs, links and punctuation are
--- dropped so the name reads as a topic, not a copy of the line.
function M.suggest_name(line)
    local text = line:gsub('^%s*%- %[.%]%s*!?', '')
    -- Drop refs (right to left so byte columns stay valid), then punctuation.
    local refs = links.refs(text)
    for i = #refs, 1, -1 do
        text = text:sub(1, refs[i].from - 1) .. text:sub(refs[i].to + 1)
    end
    text = text:gsub('%b()', ''):gsub('[^%w%s%-]', ' ')

    local words = {}
    for w in text:gmatch '%S+' do
        if #words >= M.config.suggest_words then
            break
        end
        words[#words + 1] = w
    end

    local name = table.concat(words, ' ')
    local key = M.ticket(line)
    if key then
        name = key .. (name ~= '' and ' ' .. name or '')
    end
    return clean(name)
end

--- Filename stem and line token for a page name: `ABC-12 ship the widget`
--- → token `ABC-12`; any other name is its own token.
function M.target(name)
    local stem = clean(name)
    local key = stem:match '^(%u+%-%d+)$' or stem:match '^(%u+%-%d+) '
    return stem, key or stem
end

--- Pure split of the task at `row` (1-based) for promotion.
--- @return string[] kept   the task line + open subtasks (with subtrees)
--- @return string[] moved  everything else in the block, dedented so the
---                         children's level sits at column 0
--- @return integer  last   last line of the block
function M.split(lines, row)
    local last = migrate.block_end(lines, row)
    local kept, moved = { lines[row] }, {}
    local child_indent = row < last and indent_width(lines[row + 1]) or 0

    local function dedent(line, by)
        return line:sub(math.max(0, math.min(by, indent_width(line))) + 1)
    end

    -- Items in [from, to]: an open task stays with its whole subtree,
    -- re-indented to the children's level; anything else moves, and its own
    -- children are walked again so an open task nested under it stays too.
    local function walk(from, to)
        local i = from
        while i <= to do
            local item_end = migrate.block_end(lines, i)
            if is_open_task(lines[i]) then
                local shift = indent_width(lines[i]) - child_indent
                for k = i, item_end do
                    kept[#kept + 1] = dedent(lines[k], shift)
                end
            else
                moved[#moved + 1] = dedent(lines[i], child_indent)
                walk(i + 1, item_end)
            end
            i = item_end + 1
        end
    end

    walk(row + 1, last)
    return kept, moved, last
end

--- Task line with its page token appended (unchanged when already there).
function M.with_token(line, token)
    if M.token(line) == token then
        return line
    end
    return (line:gsub('%s+$', '')) .. ' [[' .. token .. ']]'
end

--- Page contents after appending `moved`: a new page gets its H1.
function M.page_lines(existing, stem, moved)
    local out = existing and vim.list_slice(existing) or { '# ' .. stem, '' }
    while #out > 1 and out[#out]:match '^%s*$' do
        out[#out] = nil
    end
    if #moved > 0 and #out == 1 then
        out[#out + 1] = ''
    end
    return vim.list_extend(out, moved)
end

-- Write `lines` to `path`, through its buffer when one is loaded so an open
-- page never sees a file changed underneath it (W12).
local function save(path, lines)
    local buf = vim.fn.bufnr(path)
    if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
        vim.api.nvim_buf_call(buf, function()
            vim.cmd 'silent write'
        end)
    else
        vim.fn.writefile(lines, path)
    end
end

--- Promote the task at `row` of the current buffer to the page `name`.
--- A two-file transaction like open_today: the page is written to disk
--- BEFORE the moved lines leave the note, so an interruption duplicates
--- details instead of losing them. Returns the page path.
function M.promote(row, name)
    local buf = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    if not is_task(lines[row] or '') then
        vim.notify('bujo: not a task line', vim.log.levels.WARN)
        return nil
    end

    local stem, token = M.target(name)
    if stem == '' then
        return nil
    end
    local path = links.note_path(token) or (M.config.root .. '/notes/' .. stem .. '.md')
    -- A loaded page buffer may hold unsaved edits: start from it, not disk.
    local page_buf = vim.fn.bufnr(path)
    local existing
    if page_buf ~= -1 and vim.api.nvim_buf_is_loaded(page_buf) then
        existing = vim.api.nvim_buf_get_lines(page_buf, 0, -1, false)
    elseif vim.fn.filereadable(path) == 1 then
        existing = vim.fn.readfile(path)
    end

    local kept, moved, last = M.split(lines, row)
    kept[1] = M.with_token(kept[1], token)

    vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
    save(path, M.page_lines(existing, stem, moved))

    vim.api.nvim_buf_set_lines(buf, row - 1, last, false, kept)
    if vim.api.nvim_buf_get_name(buf) ~= '' then
        vim.cmd 'silent write'
    end
    -- Say which file got the lines: a key or name can match a note that
    -- predates the page system, and an append there should never be silent.
    local verb = existing and 'appended to' or 'created'
    vim.notify(string.format('bujo: %s %s (%d line(s) moved)', verb, vim.fn.fnamemodify(path, ':t'), #moved), vim.log.levels.INFO)
    return path
end

local function edit(path)
    vim.cmd.edit(vim.fn.fnameescape(path))
end

-- Ask for the page name, prefilled with what the line already points at: a
-- dangling token, an existing page for its ticket, or a suggestion.
local function ask(line, on_name)
    local token = M.token(line)
    local key = M.ticket(line)
    local existing = key and links.note_path(key)
    local default = token or (existing and vim.fn.fnamemodify(existing, ':t:r')) or M.suggest_name(line)
    vim.ui.input({ prompt = 'Promote to page: ', default = default }, function(name)
        if name and vim.trim(name) ~= '' then
            on_name(name)
        end
    end)
end

--- <CR>: on a task line with a page, enter it; on a task without one, ask
--- for a name (suggested from the line), promote, and enter. Elsewhere,
--- plain <CR>.
function M.enter()
    local line = vim.api.nvim_get_current_line()
    if not is_task(line) then
        vim.api.nvim_feedkeys(vim.keycode '<CR>', 'n', false)
        return
    end

    local token = M.token(line)
    local path = token and links.note_path(token)
    if path then
        edit(path)
        return
    end

    local row = vim.api.nvim_win_get_cursor(0)[1]
    ask(line, function(name)
        local page = M.promote(row, name)
        if page then
            edit(page)
        end
    end)
end

--- :BujoPromote / <leader>np — promote without entering. On a task that
--- already has a page, this appends any new detail lines to it.
function M.promote_prompt()
    local row = vim.api.nvim_win_get_cursor(0)[1]
    ask(vim.api.nvim_get_current_line(), function(name)
        M.promote(row, name)
    end)
end

function M.setup(opts)
    M.config = vim.tbl_deep_extend('force', M.config, opts or {})

    vim.api.nvim_create_user_command('BujoPromote', M.promote_prompt, { desc = "Move the task's details into its page" })
    vim.keymap.set('n', '<leader>np', M.promote_prompt, { desc = 'Promote task to a page' })

    local group = vim.api.nvim_create_augroup('bujo-page', { clear = true })
    vim.api.nvim_create_autocmd('FileType', {
        group = group,
        pattern = 'markdown',
        callback = function(a)
            vim.keymap.set('n', '<CR>', M.enter, { buffer = a.buf, desc = 'Enter task page (promote if none)' })
        end,
    })
end

return M
