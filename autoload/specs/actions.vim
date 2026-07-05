" Non-picker operations. Also invoked by the picker and dashboard mappings.

" Show a change or spec as markdown in a scratch buffer.
" typ: v:null | 'change' | 'spec' (passed as --type when given)
function! specs#actions#show(name, typ) abort
  if a:name is v:null || a:name ==# ''
    call specs#ui#notify('show: missing item name', 'warn')
    return
  endif
  let l:args = ['show', a:name]
  if a:typ isnot v:null && a:typ !=# ''
    let l:args += ['--type', a:typ]
  endif
  call specs#cli#run(l:args, v:null, function('s:show_done', [a:name]))
endfunction

function! s:show_done(name, res, err) abort
  if a:err isnot v:null || a:res is v:null
    return
  endif
  call specs#ui#open_scratch(specs#ui#to_lines(a:res.stdout),
        \ {'title': 'specs://show/' . a:name, 'filetype': 'markdown'})
endfunction

" Fetch a change/spec's markdown into a string (used by the previewers).
" Cb is called as Cb(text) with the markdown, or v:null on failure.
function! specs#actions#show_text(name, typ, Cb) abort
  let l:args = ['show', a:name]
  if a:typ isnot v:null && a:typ !=# ''
    let l:args += ['--type', a:typ]
  endif
  call specs#cli#run(l:args, v:null, function('s:show_text_done', [a:Cb]))
endfunction

function! s:show_text_done(Cb, res, err) abort
  call a:Cb((a:err is v:null && a:res isnot v:null) ? a:res.stdout : v:null)
endfunction

" Open a diff of a change's proposed spec deltas against the current top-level
" spec they touch, one tab per capability. We don't reconstruct the merged
" result ourselves — that's `openspec archive`'s job — we just diff the two real
" files (Vim's diff engine renders a missing "before" file as entirely added).
function! specs#actions#diff(name) abort
  if a:name is v:null || a:name ==# ''
    call specs#ui#notify('diff: missing change name', 'warn')
    return
  endif
  call specs#cli#run_json(['show', a:name, '--type', 'change', '--deltas-only'],
        \ function('s:diff_done', [a:name]))
endfunction

function! s:diff_done(name, data, err) abort
  if a:err isnot v:null || type(a:data) != v:t_dict
    return
  endif
  let l:deltas = specs#util#list(get(a:data, 'deltas', []))
  if empty(l:deltas)
    call specs#ui#notify("No spec deltas found for '" . a:name . "'", 'info')
    return
  endif
  let l:root = specs#cli#root()
  if l:root ==# ''
    return
  endif

  let l:seen = {}
  let l:capabilities = []
  for l:d in l:deltas
    if type(l:d) == v:t_dict && get(l:d, 'spec', v:null) isnot v:null && !has_key(l:seen, l:d.spec)
      let l:seen[l:d.spec] = 1
      call add(l:capabilities, l:d.spec)
    endif
  endfor

  for l:capability in l:capabilities
    let l:before = l:root . '/openspec/specs/' . l:capability . '/spec.md'
    let l:after = l:root . '/openspec/changes/' . a:name . '/specs/' . l:capability . '/spec.md'
    execute 'tabedit ' . fnameescape(l:after)
    execute 'vert diffsplit ' . fnameescape(l:before)
  endfor
endfunction

" Line number of the Nth (0-indexed) "### Requirement:" heading in a spec file,
" matching the `requirements.<N>.text` issue paths the CLI emits for specs.
" Returns 0 when not found.
function! s:requirement_heading_line(file, n) abort
  try
    let l:lines = readfile(a:file)
  catch
    return 0
  endtry
  let l:count = -1
  let l:i = 0
  for l:line in l:lines
    let l:i += 1
    if l:line =~# '^### Requirement:'
      let l:count += 1
      if l:count == a:n
        return l:i
      endif
    endif
  endfor
  return 0
endfunction

" Best-effort file + line for a validate issue, using whatever location detail
" the CLI's `issue.path` provides: `requirements.<N>.text` for specs (mapped to
" the Nth requirement heading), a delta spec's relative path for changes, or the
" item's root artifact when the issue is file-wide (`path == "file"`).
" Returns [file, lnum, message].
function! s:issue_location(item, issue, root) abort
  let l:is_dict = type(a:issue) == v:t_dict
  let l:msg = l:is_dict ? get(a:issue, 'message', string(a:issue)) : a:issue
  let l:path = l:is_dict ? get(a:issue, 'path', v:null) : v:null
  let l:file = ''
  let l:lnum = 0

  if get(a:item, 'type', '') ==# 'spec'
    let l:file = a:root . '/openspec/specs/' . get(a:item, 'id', '') . '/spec.md'
    if l:path isnot v:null
      let l:n = matchstr(l:path, '^requirements\.\zs\d\+\ze\.')
      if l:n !=# ''
        let l:lnum = s:requirement_heading_line(l:file, str2nr(l:n))
      endif
    endif
  elseif l:path isnot v:null && l:path !=# 'file' && l:path =~# '\.md$'
    let l:file = a:root . '/openspec/changes/' . get(a:item, 'id', '') . '/specs/' . l:path
  else
    let l:file = a:root . '/openspec/changes/' . get(a:item, 'id', '') . '/proposal.md'
  endif

  return [l:file, l:lnum > 0 ? l:lnum : 1, l:msg]
endfunction

" Validate one item, or --all, and populate the quickfix list with its issues so
" :cnext/:cprev navigate straight to the offending file and (when the CLI's issue
" path resolves to one) line.
" name: v:null / '' / 'all' for --all, else a single item name.
function! specs#actions#validate(name) abort
  let l:args = ['validate']
  if a:name is v:null || a:name ==# '' || a:name ==# 'all'
    call add(l:args, '--all')
  else
    call add(l:args, a:name)
  endif
  " `openspec validate` exits 1 when any item is invalid — the normal, expected
  " outcome we're here to report, not a tool failure.
  call specs#cli#run_json(l:args, function('s:validate_done', [a:name]), {'ok_codes': [0, 1]})
endfunction

function! s:validate_done(name, data, err) abort
  if a:err isnot v:null
    return
  endif
  let l:root = specs#cli#root()
  let l:items = (type(a:data) == v:t_dict) ? specs#util#list(get(a:data, 'items', [])) : []
  let l:qf = []
  for l:item in l:items
    for l:issue in specs#util#list(get(l:item, 'issues', []))
      let [l:file, l:lnum, l:msg] = s:issue_location(l:item, l:issue, l:root)
      let l:level = type(l:issue) == v:t_dict ? get(l:issue, 'level', v:null) : v:null
      let l:id = get(l:item, 'id', (a:name is v:null ? '?' : a:name))
      call add(l:qf, {
            \ 'filename': l:file,
            \ 'lnum': l:lnum,
            \ 'text': printf('[%s] %s', l:id, l:msg),
            \ 'type': (l:level isnot v:null && l:level =~# '^WARN') ? 'W' : 'E',
            \ })
    endfor
  endfor

  if empty(l:qf)
    call specs#ui#notify('Validation passed', 'info')
    call setqflist([], 'r', {'title': 'openspec validate', 'items': []})
    return
  endif

  call setqflist([], ' ', {'title': 'openspec validate', 'items': l:qf})
  copen
endfunction

" Render artifact completion status for a change.
function! specs#actions#status(name) abort
  if a:name is v:null || a:name ==# ''
    call specs#ui#notify('status: missing change name', 'warn')
    return
  endif
  call specs#cli#run_json(['status', '--change', a:name], function('s:status_done', [a:name]))
endfunction

function! s:status_done(name, data, err) abort
  if a:err isnot v:null || type(a:data) != v:t_dict
    return
  endif
  let l:icons = {'ready': '✓', 'blocked': '⋯', 'complete': '✓', 'pending': '○'}
  let l:complete = get(a:data, 'isComplete', v:false)
  let l:complete_s = (l:complete is v:true) ? 'true' : 'false'
  let l:lines = [
        \ '# status: ' . get(a:data, 'changeName', a:name),
        \ '',
        \ 'schema: ' . get(a:data, 'schemaName', '?'),
        \ 'complete: ' . l:complete_s,
        \ '',
        \ '## artifacts',
        \ ]
  for l:art in specs#util#list(get(a:data, 'artifacts', []))
    let l:status = get(l:art, 'status', '')
    let l:icon = get(l:icons, l:status, '•')
    let l:line = printf('%s %-10s %s', l:icon, l:status, get(l:art, 'id', ''))
    let l:deps = specs#util#list(get(l:art, 'missingDeps', []))
    if !empty(l:deps)
      let l:line .= '  (needs: ' . join(l:deps, ', ') . ')'
    endif
    call add(l:lines, l:line)
  endfor
  call specs#ui#open_scratch(l:lines, {'title': 'specs://status/' . a:name, 'filetype': 'markdown'})
endfunction

" Seed a freshly created, still-empty artifact buffer from its schema template.
" No-ops if the buffer already has content, so it never clobbers real work.
function! s:seed_from_template(bufnr, artifact_id, schema) abort
  let l:args = ['templates']
  if a:schema isnot v:null && a:schema !=# ''
    let l:args += ['--schema', a:schema]
  endif
  call specs#cli#run_json(l:args, function('s:seed_apply', [a:bufnr, a:artifact_id]))
endfunction

function! s:seed_apply(bufnr, artifact_id, data, err) abort
  if a:err isnot v:null || !bufexists(a:bufnr) || type(a:data) != v:t_dict
    return
  endif
  let l:entry = get(a:data, a:artifact_id, v:null)
  if type(l:entry) != v:t_dict || !has_key(l:entry, 'path')
    return
  endif
  let l:existing = getbufline(a:bufnr, 1, '$')
  if len(l:existing) > 1 || get(l:existing, 0, '') !=# ''
    return
  endif
  try
    let l:template = readfile(l:entry.path)
  catch
    return
  endtry
  call setbufline(a:bufnr, 1, l:template)
  if bufnr('%') == a:bufnr
    call cursor(1, 1)
  endif
endfunction

" Open a freshly created change's first ready artifact (usually proposal.md) in a
" new tab, seeded from its schema template. A tab keeps this safe to call from
" anywhere — a picker sink, the dashboard panel, or a plain buffer — without
" clobbering whatever window/split the caller was using.
function! s:open_first_artifact(name) abort
  call specs#cli#run_json(['status', '--change', a:name], function('s:open_first_artifact_done', [a:name]))
endfunction

function! s:open_first_artifact_done(name, data, err) abort
  if a:err isnot v:null || type(a:data) != v:t_dict
    return
  endif
  let l:target = v:null
  for l:art in specs#util#list(get(a:data, 'artifacts', []))
    let l:out = get(l:art, 'outputPath', v:null)
    if get(l:art, 'status', '') ==# 'ready' && l:out isnot v:null && l:out !=# '' && stridx(l:out, '*') < 0
      let l:target = l:art
      break
    endif
  endfor
  if l:target is v:null
    return
  endif
  let l:root = specs#cli#root()
  if l:root ==# ''
    return
  endif
  let l:path = l:root . '/openspec/changes/' . a:name . '/' . l:target.outputPath
  execute 'tabedit ' . fnameescape(l:path)
  call s:seed_from_template(bufnr('%'), get(l:target, 'id', ''), get(a:data, 'schemaName', v:null))
endfunction

" Create a new change. Prompts for a name when none is given.
" name: v:null to prompt, or a change name.
" On_done: v:null or a funcref invoked after successful creation.
function! specs#actions#new_change(name, On_done) abort
  if a:name isnot v:null && a:name !=# ''
    call s:new_create(a:name, a:On_done)
  else
    let l:input = input('New change name: ')
    call s:new_create(l:input, a:On_done)
  endif
endfunction

function! s:new_create(n, On_done) abort
  if a:n is v:null || a:n ==# ''
    return
  endif
  call specs#cli#run(['new', 'change', a:n], v:null, function('s:new_done', [a:n, a:On_done]))
endfunction

function! s:new_done(n, On_done, res, err) abort
  if a:err isnot v:null || a:res is v:null
    return
  endif
  call specs#ui#notify("Created change '" . a:n . "'", 'info')
  call s:open_first_artifact(a:n)
  if a:On_done isnot v:null
    call a:On_done()
  endif
endfunction

" Archive a change after a confirmation prompt.
function! specs#actions#archive(name, On_done) abort
  if a:name is v:null || a:name ==# ''
    call specs#ui#notify('archive: missing change name', 'warn')
    return
  endif
  if confirm("Archive change '" . a:name . "'?", "&Yes\n&No", 2) != 1
    return
  endif
  call specs#cli#run(['archive', a:name, '-y'], v:null, function('s:archive_done', [a:name, a:On_done]))
endfunction

function! s:archive_done(name, On_done, res, err) abort
  if a:err isnot v:null || a:res is v:null
    return
  endif
  call specs#cli#clear_cache()
  call specs#ui#notify("Archived '" . a:name . "'", 'info')
  if a:On_done isnot v:null
    call a:On_done()
  endif
endfunction
