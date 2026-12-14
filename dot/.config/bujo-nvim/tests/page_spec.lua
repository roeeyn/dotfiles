-- Specs for bujo.page: what promote moves, the token it leaves on the task
-- line, and the write order of its two-file transaction.

local page = require 'bujo.page'
local links = require 'bujo.links'

describe('bujo.page', function()
    describe('split', function()
        it('moves notes and finished subtasks, keeps open subtasks in place', function()
            local lines = {
                '- [ ] Ship the widget ABC-12',
                '    - [x] write the spec',
                '        - 12-01: drafted',
                '    - [ ] review the PR',
                '        - waiting on Sam',
                '    - [-] old idea',
                '    - 12-02: status note',
                '- [ ] unrelated',
            }
            local kept, moved, last = page.split(lines, 1)
            assert.same({
                '- [ ] Ship the widget ABC-12',
                '    - [ ] review the PR',
                '        - waiting on Sam',
            }, kept)
            assert.same({
                '- [x] write the spec',
                '    - 12-01: drafted',
                '- [-] old idea',
                '- 12-02: status note',
            }, moved)
            assert.equal(7, last)
        end)

        it('uses the migration block rule: a blank line ends the block', function()
            local lines = { '- [ ] a', '    - note', '', '    - after blank' }
            local kept, moved, last = page.split(lines, 1)
            assert.same({ '- [ ] a' }, kept)
            assert.same({ '- note' }, moved)
            assert.equal(2, last)
        end)

        it('promotes an indented subtask relative to its own level', function()
            local lines = { '- [ ] parent', '    - [ ] child', '        - detail', '    - [ ] sibling' }
            local kept, moved = page.split(lines, 2)
            assert.same({ '    - [ ] child' }, kept)
            assert.same({ '- detail' }, moved)
        end)

        it('keeps an open task nested under a finished subtask in the note', function()
            local lines = {
                '- [ ] root',
                '    - [x] done step',
                '        - note on it',
                '        - [ ] follow-up still open',
                '            - its detail',
            }
            local kept, moved = page.split(lines, 1)
            assert.same({ '- [ ] root', '    - [ ] follow-up still open', '        - its detail' }, kept)
            assert.same({ '- [x] done step', '    - note on it' }, moved)
        end)

        it('handles a task with no children', function()
            local kept, moved, last = page.split({ '- [ ] lonely', '- [ ] next' }, 1)
            assert.same({ '- [ ] lonely' }, kept)
            assert.same({}, moved)
            assert.equal(1, last)
        end)
    end)

    describe('target / suggest_name', function()
        it('keys ticket pages by the ticket, other pages by their name', function()
            assert.same({ 'ABC-12 ship the widget', 'ABC-12' }, { page.target 'ABC-12 ship the widget' })
            assert.same({ 'ABC-12', 'ABC-12' }, { page.target 'ABC-12' })
            assert.same({ 'team checkin', 'team checkin' }, { page.target 'team checkin' })
        end)

        it('strips characters that break filenames or wikilinks', function()
            assert.same({ 'ab', 'ab' }, { page.target 'a/[b]' })
        end)

        it('suggests <KEY> plus the first words, without refs or punctuation', function()
            assert.equal('ABC-12 Check stop-escalation on accepted', page.suggest_name '- [ ] Check stop-escalation on accepted ABC-12, now blocking XY-9')
            assert.equal('XY-9 Review the widget', page.suggest_name '- [ ] !Review the widget repo#4 (XY-9)')
            assert.equal('Ping the team anything', page.suggest_name '    - [ ] Ping the team: anything needed?')
        end)
    end)

    describe('token', function()
        it('is the last wikilink on a task line', function()
            assert.equal('ABC-12', page.token '- [ ] see [[other note]] then ship ABC-12 [[ABC-12]]')
            assert.is_nil(page.token '- [ ] no page ABC-12')
            assert.is_nil(page.token '- just a bullet [[x]]')
        end)

        it('is appended once', function()
            local line = page.with_token('- [ ] ship ABC-12 ', 'ABC-12')
            assert.equal('- [ ] ship ABC-12 [[ABC-12]]', line)
            assert.equal(line, page.with_token(line, 'ABC-12'))
        end)

        it('leaves gx on the bare ref pointing at the browser', function()
            local line = '- [ ] ship ABC-12 [[ABC-12]]'
            local url, kind = links.find(line, line:find 'ABC' + 1)
            assert.equal('jira', kind)
            assert.equal(links.config.jira .. 'ABC-12', url)
        end)
    end)

    describe('promote', function()
        local root, saved_links, saved_page, real_writefile

        before_each(function()
            root = vim.fn.tempname()
            vim.fn.mkdir(root .. '/notes', 'p')
            vim.fn.mkdir(root .. '/2026/12', 'p')
            saved_links, saved_page = links.config.root, page.config.root
            links.config.root, page.config.root = root, root
            real_writefile = vim.fn.writefile
        end)

        after_each(function()
            vim.fn.writefile = nil
            links.config.root, page.config.root = saved_links, saved_page
            vim.cmd 'silent! %bwipeout!'
            vim.fn.delete(root, 'rf')
        end)

        local function open_daily(lines)
            local path = root .. '/2026/12/2026-12-14.md'
            real_writefile(lines, path)
            vim.cmd.edit(vim.fn.fnameescape(path))
            return path
        end

        it('creates the page, links the task, and saves both files', function()
            local daily = open_daily { '# Monday', '', '- [ ] Ship the widget ABC-12', '    - [x] spec', '    - [ ] review', '    - note' }

            local path = page.promote(3, 'ABC-12 ship the widget')

            assert.equal(root .. '/notes/ABC-12 ship the widget.md', path)
            assert.same({ '# ABC-12 ship the widget', '', '- [x] spec', '- note' }, vim.fn.readfile(path))
            assert.same({ '# Monday', '', '- [ ] Ship the widget ABC-12 [[ABC-12]]', '    - [ ] review' }, vim.fn.readfile(daily))
            assert.equal(path, links.note_path 'ABC-12')
        end)

        it('appends to an existing ticket page on a second promote', function()
            real_writefile({ '# ABC-12 ship the widget', '', '- old', '' }, root .. '/notes/ABC-12 ship the widget.md')
            open_daily { '- [ ] Ship ABC-12 [[ABC-12]]', '    - 12-15: new status' }

            local path = page.promote(1, 'ABC-12')

            assert.same({ '# ABC-12 ship the widget', '', '- old', '- 12-15: new status' }, vim.fn.readfile(path))
            assert.same({ '- [ ] Ship ABC-12 [[ABC-12]]' }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
        end)

        it('keeps unsaved edits of an open page buffer', function()
            local path = root .. '/notes/ABC-12 ship.md'
            real_writefile({ '# ABC-12 ship', '', '- saved' }, path)
            vim.cmd.edit(vim.fn.fnameescape(path))
            vim.api.nvim_buf_set_lines(0, -1, -1, false, { '- typed, not saved' })
            open_daily { '- [ ] Ship ABC-12 [[ABC-12]]', '    - new status' }

            page.promote(1, 'ABC-12')

            assert.same({ '# ABC-12 ship', '', '- saved', '- typed, not saved', '- new status' }, vim.fn.readfile(path))
        end)

        it('names a ticketless page by its name', function()
            open_daily { '- [ ] Ping the team', '    - ask about the release' }
            local path = page.promote(1, 'team checkin')
            assert.equal(root .. '/notes/team checkin.md', path)
            assert.equal('- [ ] Ping the team [[team checkin]]', vim.api.nvim_buf_get_lines(0, 0, 1, false)[1])
        end)

        it('writes the page before the daily note loses the lines', function()
            local daily = open_daily { '- [ ] Ship ABC-12', '    - detail' }
            local order = {}
            vim.fn.writefile = function(lines, p, ...)
                order[#order + 1] = p
                return real_writefile(lines, p, ...)
            end
            local au = vim.api.nvim_create_autocmd('BufWritePost', {
                callback = function(a)
                    order[#order + 1] = vim.api.nvim_buf_get_name(a.buf)
                end,
            })

            local path = page.promote(1, 'ABC-12 ship')
            vim.api.nvim_del_autocmd(au)

            assert.same({ vim.fn.resolve(path), vim.fn.resolve(daily) }, vim.tbl_map(vim.fn.resolve, order))
        end)

        it('refuses a line that is not a task', function()
            open_daily { '- just a note', '    - child' }
            assert.is_nil(page.promote(1, 'x'))
            assert.equal(0, vim.fn.filereadable(root .. '/notes/x.md'))
        end)
    end)
end)
