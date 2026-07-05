" Native, navigable dashboard: a persistent, collapsible tree of changes and
" specs (undotree-style) with a jump-to preview pane. Replaces shelling out to
" the external `openspec view` terminal, which was a one-shot, non-interactive
" printout that vanished with the job.

let s:ICON_EXPANDED = '▾'
let s:ICON_COLLAPSED = '▸'
let s:ICON_LEAF = ' '

" One entry per open dashboard buffer, keyed by bufnr:
"   { 'tree', 'line_map', 'expanded', 'win', 'preview_win', 'preview_buf' }
let s:state = {}

function! s:win_valid(id) abort
  return a:id isnot v:null && !empty(getwininfo(a:id))
endfunction

function! s:close_win(id) abort
  if !s:win_valid(a:id)
    return
  endif
  let l:nr = win_id2win(a:id)
  if l:nr > 0
    execute l:nr . 'close'
  endif
endfunction

function! s:change_icon(status) abort
  let l:by = {'complete': '✓', 'in-progress': '◐', 'no-tasks': '○'}
  return get(l:by, a:status, '•')
endfunction

function! s:artifact_icon(status) abort
  " Real values from `openspec status --change`: "blocked" (deps unmet),
  " "ready" (unblocked, not yet written), "done" (artifact file exists).
  let l:by = {'done': '✓', 'ready': '○', 'blocked': '⋯'}
  return get(l:by, a:status, '•')
endfunction

" Parse a tasks.md file's `- [ ]`/`- [x]` lines into leaf task nodes carrying
" enough to toggle and rewrite that exact line later.
function! s:parse_tasks(path) abort
  try
    let l:lines = readfile(a:path)
  catch
    return [{'key': a:path . ':err', 'kind': 'info', 'label': '(tasks file unavailable)', 'expandable': 0}]
  endtry
  let l:tasks = []
  let l:i = 0
  for l:line in l:lines
    let l:i += 1
    let l:m = matchlist(l:line, '^\s*-\s\[\([ xX]\)\]\s*\(.*\)$')
    if !empty(l:m)
      let l:checked = l:m[1] !=# ' '
      call add(l:tasks, {
            \ 'key': a:path . ':' . l:i,
            \ 'kind': 'task',
            \ 'label': '[' . (l:checked ? 'x' : ' ') . '] ' . l:m[2],
            \ 'expandable': 0,
            \ 'file': a:path,
            \ 'lnum': l:i,
            \ 'checked': l:checked,
            \ })
    endif
  endfor
  if empty(l:tasks)
    call add(l:tasks, {'key': a:path . ':none', 'kind': 'info', 'label': '(no tasks)', 'expandable': 0})
  endif
  return l:tasks
endfunction

" Lazy child loader for the `tasks` artifact node — bound to its tasks.md path.
function! s:load_tasks(path, node, Done) abort
  let a:node.children = s:parse_tasks(a:path)
  let a:node.loaded = 1
  call a:Done()
endfunction

" Fetch and shape a change's artifact checklist into leaf nodes (lazy child
" loader). The `tasks` artifact, once unblocked, is itself expandable into its
" individual checkbox tasks.
function! s:load_change_children(node, Cb) abort
  call specs#cli#run_json(['status', '--change', a:node.name],
        \ function('s:load_change_children_done', [a:node, a:Cb]))
endfunction

function! s:load_change_children_done(node, Cb, data, err) abort
  let l:kids = []
  if a:err isnot v:null || type(a:data) != v:t_dict
    call add(l:kids, {'key': a:node.key . ':err', 'kind': 'info', 'label': '(status unavailable)', 'expandable': 0})
  else
    let l:root = specs#cli#root()
    for l:art in specs#util#list(get(a:data, 'artifacts', []))
      let l:status = get(l:art, 'status', '')
      let l:id = get(l:art, 'id', '')
      let l:line = printf('%s %-10s %s', s:artifact_icon(l:status), l:status, l:id)
      let l:deps = specs#util#list(get(l:art, 'missingDeps', []))
      if !empty(l:deps)
        let l:line .= '  (needs: ' . join(l:deps, ', ') . ')'
      endif
      let l:art_node = {'key': a:node.key . ':' . l:id, 'kind': 'artifact', 'label': l:line, 'expandable': 0}
      let l:out = get(l:art, 'outputPath', v:null)
      if l:id ==# 'tasks' && l:status !=# 'blocked' && l:root !=# '' && l:out isnot v:null && l:out !=# ''
        let l:path = l:root . '/openspec/changes/' . a:node.name . '/' . l:out
        let l:art_node.expandable = 1
        let l:art_node.expanded = 0
        let l:art_node.loaded = 0
        let l:art_node.children = []
        let l:art_node.load = function('s:load_tasks', [l:path])
      endif
      call add(l:kids, l:art_node)
    endfor
    if empty(l:kids)
      call add(l:kids, {'key': a:node.key . ':none', 'kind': 'info', 'label': '(no artifacts)', 'expandable': 0})
    endif
  endif
  let a:node.children = l:kids
  let a:node.loaded = 1
  call a:Cb()
endfunction

" Build the two-section root tree from `list` data, restoring expand state by key.
function! s:build_tree(changes, specs, expanded) abort
  let l:change_nodes = []
  for l:c in specs#util#list(a:changes)
    let l:key = 'change:' . l:c.name
    call add(l:change_nodes, {
          \ 'key': l:key,
          \ 'kind': 'change',
          \ 'name': l:c.name,
          \ 'label': printf('%s %-40s %d/%d', s:change_icon(get(l:c, 'status', '')), l:c.name,
          \                 get(l:c, 'completedTasks', 0), get(l:c, 'totalTasks', 0)),
          \ 'expandable': 1,
          \ 'expanded': get(a:expanded, l:key, 0),
          \ 'loaded': 0,
          \ 'children': [],
          \ 'load': function('s:load_change_children'),
          \ })
  endfor

  let l:spec_nodes = []
  for l:s in specs#util#list(a:specs)
    let l:name = type(l:s) == v:t_string ? l:s : (has_key(l:s, 'name') ? l:s.name : get(l:s, 'id', ''))
    call add(l:spec_nodes, {
          \ 'key': 'spec:' . l:name,
          \ 'kind': 'spec',
          \ 'name': l:name,
          \ 'label': '▪ ' . l:name,
          \ 'expandable': 0,
          \ })
  endfor

  return [
        \ {
        \   'key': 'section:changes', 'kind': 'section',
        \   'label': printf('Changes (%d)', len(l:change_nodes)),
        \   'expandable': 1, 'expanded': get(a:expanded, 'section:changes', 1),
        \   'loaded': 1, 'children': l:change_nodes,
        \ },
        \ {
        \   'key': 'section:specs', 'kind': 'section',
        \   'label': printf('Specs (%d)', len(l:spec_nodes)),
        \   'expandable': 1, 'expanded': get(a:expanded, 'section:specs', 1),
        \   'loaded': 1, 'children': l:spec_nodes,
        \ },
        \ ]
endfunction

function! s:walk(nodes, depth, lines, line_map) abort
  for l:node in a:nodes
    let l:indent = repeat('  ', a:depth)
    let l:marker = get(l:node, 'expandable', 0)
          \ ? (get(l:node, 'expanded', 0) ? s:ICON_EXPANDED : s:ICON_COLLAPSED)
          \ : s:ICON_LEAF
    call add(a:lines, l:indent . l:marker . ' ' . l:node.label)
    let a:line_map[len(a:lines)] = l:node
    if get(l:node, 'expandable', 0) && get(l:node, 'expanded', 0)
      if get(l:node, 'loaded', 0)
        call s:walk(l:node.children, a:depth + 1, a:lines, a:line_map)
      else
        call add(a:lines, l:indent . '    loading…')
      endif
    endif
  endfor
endfunction

function! s:render(buf) abort
  let l:st = get(s:state, a:buf, v:null)
  if l:st is v:null
    return
  endif
  let l:lines = []
  let l:line_map = {}
  call s:walk(l:st.tree, 0, l:lines, l:line_map)
  let l:st.line_map = l:line_map

  call setbufvar(a:buf, '&modifiable', 1)
  silent! call deletebufline(a:buf, 1, '$')
  call setbufline(a:buf, 1, empty(l:lines) ? [''] : l:lines)
  call setbufvar(a:buf, '&modifiable', 0)
endfunction

" The node under the cursor. Mappings fire in the dashboard window, so the
" current line resolves to the right node without threading a window id through.
function! s:node_at_cursor(buf) abort
  let l:st = get(s:state, a:buf, v:null)
  if l:st is v:null
    return v:null
  endif
  return get(l:st.line_map, line('.'), v:null)
endfunction

function! s:ensure_preview_win(st) abort
  if has_key(a:st, 'preview_win') && s:win_valid(a:st.preview_win)
    return a:st.preview_win
  endif
  let l:current = win_getid()
  call win_gotoid(a:st.win)
  rightbelow vsplit
  enew
  setlocal buftype=nofile bufhidden=wipe noswapfile
  setlocal filetype=markdown
  let a:st.preview_win = win_getid()
  let a:st.preview_buf = bufnr('%')
  if s:win_valid(l:current)
    call win_gotoid(l:current)
  endif
  return a:st.preview_win
endfunction

function! s:preview_node(buf, node) abort
  let l:st = get(s:state, a:buf, v:null)
  if l:st is v:null
    return
  endif
  call s:ensure_preview_win(l:st)
  call specs#actions#show_text(a:node.name, a:node.kind, function('s:preview_apply', [a:buf]))
endfunction

function! s:preview_apply(buf, text) abort
  let l:st = get(s:state, a:buf, v:null)
  if l:st is v:null || !has_key(l:st, 'preview_buf') || !bufexists(l:st.preview_buf)
    return
  endif
  call setbufvar(l:st.preview_buf, '&modifiable', 1)
  silent! call deletebufline(l:st.preview_buf, 1, '$')
  call setbufline(l:st.preview_buf, 1, specs#ui#to_lines(a:text is v:null ? '(no preview)' : a:text))
  call setbufvar(l:st.preview_buf, '&modifiable', 0)
endfunction

function! s:after_load(buf, ...) abort
  if bufexists(a:buf)
    call s:render(a:buf)
  endif
endfunction

function! s:toggle_node(buf) abort
  let l:node = s:node_at_cursor(a:buf)
  if l:node is v:null || !get(l:node, 'expandable', 0)
    return
  endif
  let l:st = s:state[a:buf]
  let l:node.expanded = !get(l:node, 'expanded', 0)
  let l:st.expanded[l:node.key] = l:node.expanded
  if l:node.expanded && !get(l:node, 'loaded', 0)
    call s:render(a:buf) " show 'loading…' immediately
    call l:node.load(l:node, function('s:after_load', [a:buf]))
    return
  endif
  call s:render(a:buf)
endfunction

" Persist a task-file edit, preferring a real :write through a window showing the
" buffer (clears 'modified', runs autocommands) and falling back to writefile()
" for a loaded-but-hidden or on-disk-only file.
function! s:save_task_file(buf, loaded, lines, file) abort
  if a:loaded
    let l:wins = win_findbuf(a:buf)
    if !empty(l:wins)
      call win_execute(l:wins[0], 'silent noautocmd write')
      return
    endif
    " Loaded but hidden: write to disk and clear the modified flag we set.
    call writefile(a:lines, a:file)
    call setbufvar(a:buf, '&modified', 0)
    return
  endif
  call writefile(a:lines, a:file)
endfunction

" Flip a task's `- [ ]`/`- [x]` line in its tasks.md, editing through any
" already-open buffer for that file (and saving it) so we never race a buffer the
" user has open, or write straight to disk otherwise.
function! s:toggle_task(buf, node) abort
  let l:open_buf = bufnr(a:node.file)
  let l:loaded = l:open_buf != -1 && bufloaded(l:open_buf)
  if l:loaded
    let l:lines = getbufline(l:open_buf, 1, '$')
  else
    try
      let l:lines = readfile(a:node.file)
    catch
      call specs#ui#notify('Failed to read ' . a:node.file, 'error')
      return
    endtry
  endif

  let l:line = get(l:lines, a:node.lnum - 1, v:null)
  if l:line is v:null
    return
  endif
  if l:line =~# '\[ \]'
    let l:new_line = substitute(l:line, '\[ \]', '[x]', '')
    let l:checked = 1
  elseif l:line =~# '\[[xX]\]'
    let l:new_line = substitute(l:line, '\[[xX]\]', '[ ]', '')
    let l:checked = 0
  else
    return
  endif

  let l:lines[a:node.lnum - 1] = l:new_line
  if l:loaded
    call setbufline(l:open_buf, a:node.lnum, l:new_line)
  endif
  try
    call s:save_task_file(l:open_buf, l:loaded, l:lines, a:node.file)
  catch
    call specs#ui#notify('Failed to write ' . a:node.file, 'error')
    return
  endtry

  let a:node.checked = l:checked
  let l:desc = matchlist(l:new_line, '^\s*-\s\[.\]\s*\(.*\)$')
  let a:node.label = '[' . (l:checked ? 'x' : ' ') . '] ' . (empty(l:desc) ? '' : l:desc[1])
  call s:render(a:buf)
endfunction

function! s:select_node(buf) abort
  let l:node = s:node_at_cursor(a:buf)
  if l:node is v:null
    return
  endif
  if l:node.kind ==# 'change' || l:node.kind ==# 'spec'
    call s:preview_node(a:buf, l:node)
  elseif l:node.kind ==# 'task'
    call s:toggle_task(a:buf, l:node)
  elseif get(l:node, 'expandable', 0)
    call s:toggle_node(a:buf)
  endif
endfunction

function! s:run_action_on_node(buf, action) abort
  let l:node = s:node_at_cursor(a:buf)
  if l:node is v:null || (l:node.kind !=# 'change' && l:node.kind !=# 'spec')
    return
  endif
  if a:action ==# 'validate'
    call specs#actions#validate(l:node.name)
  elseif a:action ==# 'status'
    call specs#actions#status(l:node.name)
  elseif a:action ==# 'archive'
    call specs#actions#archive(l:node.name, function('s:refresh_cb', [a:buf]))
  elseif a:action ==# 'diff' && l:node.kind ==# 'change'
    call specs#actions#diff(l:node.name)
  endif
endfunction

function! s:refresh_cb(buf, ...) abort
  call specs#dashboard#refresh(a:buf)
endfunction

" Dispatch a buffer-local key to its handler. Runs in the dashboard window, so
" bufnr('%') is the dashboard buffer.
function! specs#dashboard#on_key(action) abort
  let l:buf = bufnr('%')
  if a:action ==# 'select'
    call s:select_node(l:buf)
  elseif a:action ==# 'toggle'
    call s:toggle_node(l:buf)
  elseif a:action ==# 'refresh'
    call specs#dashboard#refresh(l:buf)
  elseif a:action ==# 'close'
    call specs#dashboard#close(l:buf)
  elseif a:action ==# 'new'
    call specs#actions#new_change(v:null, function('s:refresh_cb', [l:buf]))
  else
    call s:run_action_on_node(l:buf, a:action)
  endif
endfunction

" Refresh a dashboard buffer's data from the CLI, preserving expand state.
function! specs#dashboard#refresh(buf) abort
  let l:st = get(s:state, a:buf, v:null)
  if l:st is v:null
    return
  endif
  call specs#cli#run_json(['list'], function('s:refresh_changes', [a:buf]))
endfunction

function! s:refresh_changes(buf, cdata, cerr) abort
  let l:changes = (a:cerr is v:null && type(a:cdata) == v:t_dict) ? get(a:cdata, 'changes', []) : []
  call specs#cli#run_json(['list', '--specs'], function('s:refresh_specs', [a:buf, l:changes]))
endfunction

function! s:refresh_specs(buf, changes, sdata, serr) abort
  let l:specs = (a:serr is v:null && type(a:sdata) == v:t_dict) ? get(a:sdata, 'specs', []) : []
  let l:st = get(s:state, a:buf, v:null)
  if l:st is v:null
    return
  endif
  let l:st.tree = s:build_tree(a:changes, l:specs, l:st.expanded)
  call s:render(a:buf)
endfunction

" Close a dashboard's window(s); the buffer wipes itself via BufWipeout.
function! specs#dashboard#close(buf) abort
  let l:st = get(s:state, a:buf, v:null)
  if l:st is v:null
    return
  endif
  if has_key(l:st, 'preview_win')
    call s:close_win(l:st.preview_win)
  endif
  if has_key(l:st, 'win')
    call s:close_win(l:st.win)
  endif
endfunction

function! specs#dashboard#on_wipeout(buf) abort
  let l:st = get(s:state, a:buf, v:null)
  if has_key(s:state, a:buf)
    call remove(s:state, a:buf)
  endif
  if l:st isnot v:null && has_key(l:st, 'preview_win')
    call s:close_win(l:st.preview_win)
  endif
endfunction

function! s:bmap(lhs, action) abort
  execute printf('nnoremap <buffer><silent><nowait> %s :call specs#dashboard#on_key(%s)<CR>',
        \ a:lhs, string(a:action))
endfunction

function! s:setup_maps() abort
  let l:maps = specs#config#get().picker.mappings
  call s:bmap('<CR>', 'select')
  call s:bmap('o', 'toggle')
  call s:bmap('<Tab>', 'toggle')
  call s:bmap('R', 'refresh')
  call s:bmap('q', 'close')
  call s:bmap('d', 'diff')
  call s:bmap(l:maps.validate, 'validate')
  call s:bmap(l:maps.status, 'status')
  call s:bmap(l:maps.archive, 'archive')
  call s:bmap(l:maps.new, 'new')
endfunction

" Open the dashboard, or focus it if already open. Stays open — including across
" expand/collapse and preview navigation — until the user closes it with `q`.
function! specs#dashboard#open() abort
  for [l:b, l:st] in items(s:state)
    if has_key(l:st, 'win') && s:win_valid(l:st.win)
      call win_gotoid(l:st.win)
      return
    endif
    call remove(s:state, l:b)
  endfor

  execute specs#config#get().dashboard.split
  enew
  setlocal buftype=nofile bufhidden=wipe noswapfile
  setlocal filetype=specs-dashboard
  setlocal nonumber norelativenumber nowrap signcolumn=no
  silent! file specs://dashboard

  let l:buf = bufnr('%')
  let s:state[l:buf] = {'tree': [], 'line_map': {}, 'expanded': {}, 'win': win_getid()}

  call s:setup_maps()

  execute 'augroup specs_dashboard_' . l:buf
  execute '  autocmd!'
  execute printf('  autocmd BufWipeout <buffer=%d> call specs#dashboard#on_wipeout(%d)', l:buf, l:buf)
  execute 'augroup END'

  call specs#dashboard#refresh(l:buf)
endfunction
