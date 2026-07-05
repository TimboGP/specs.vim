" fzf-based pickers — the visual, list-style core of specs.vim.
" Soft-depends on fzf.vim (junegunn/fzf): functions no-op with a notice if it's
" absent, mirroring how telescope was optional in the Neovim version.

function! s:has_fzf() abort
  if exists('*fzf#run')
    return 1
  endif
  call specs#ui#notify('fzf.vim is required for pickers (or use :Specs view)', 'warn')
  return 0
endfunction

" Translate a Vim-style key (e.g. '<C-v>') to fzf's --expect notation ('ctrl-v').
function! s:fzf_key(lhs) abort
  let l:k = tolower(a:lhs)
  let l:k = substitute(l:k, '^<c-\(.\)>$', 'ctrl-\1', '')
  let l:k = substitute(l:k, '^<\(.\{-}\)>$', '\1', '')
  return l:k
endfunction

function! s:change_icon(change) abort
  let l:by = {'complete': '✓', 'in-progress': '◐', 'no-tasks': '○'}
  return get(l:by, get(a:change, 'status', ''), '•')
endfunction

" Picker over active changes.
function! specs#pickers#changes() abort
  if !s:has_fzf()
    return
  endif
  call specs#cli#run_json(['list'], function('s:changes_done'))
endfunction

function! s:changes_done(data, err) abort
  if a:err isnot v:null
    return
  endif
  let l:items = (type(a:data) == v:t_dict) ? specs#util#list(get(a:data, 'changes', [])) : []
  if empty(l:items)
    call specs#ui#notify('No changes found', 'info')
    return
  endif
  let l:source = []
  for l:c in l:items
    call add(l:source, printf("%s\t%s\t%d/%d", s:change_icon(l:c), l:c.name,
          \ get(l:c, 'completedTasks', 0), get(l:c, 'totalTasks', 0)))
  endfor
  call s:run_fzf('OpenSpec Changes', l:source, 'change')
endfunction

" Picker over specifications.
function! specs#pickers#specs() abort
  if !s:has_fzf()
    return
  endif
  call specs#cli#run_json(['list', '--specs'], function('s:specs_done'))
endfunction

function! s:specs_done(data, err) abort
  if a:err isnot v:null
    return
  endif
  let l:items = (type(a:data) == v:t_dict) ? specs#util#list(get(a:data, 'specs', [])) : []
  if empty(l:items)
    call specs#ui#notify('No specs found', 'info')
    return
  endif
  let l:source = []
  for l:s in l:items
    let l:name = type(l:s) == v:t_string ? l:s : (has_key(l:s, 'name') ? l:s.name : get(l:s, 'id', ''))
    call add(l:source, printf("▪\t%s", l:name))
  endfor
  call s:run_fzf('OpenSpec Specs', l:source, 'spec')
endfunction

" Build and launch the fzf picker. Source lines are TAB-delimited "<icon>\t<name>
" [\t<counts>]"; the name is field 2, so search/preview/sink all key off it.
" <CR> opens the detail; the configured mapping keys fire the same actions the
" dashboard/Telescope surfaces expose, via fzf's --expect.
function! s:run_fzf(title, source, typ) abort
  let l:root = specs#cli#root()
  let l:maps = specs#config#get().picker.mappings
  let l:cmd = specs#config#get().cmd
  let l:expect = join([
        \ s:fzf_key(l:maps.validate), s:fzf_key(l:maps.status),
        \ s:fzf_key(l:maps.archive), s:fzf_key(l:maps.new)], ',')
  let l:preview = printf('%s show {2} --type %s', shellescape(l:cmd), a:typ)

  let l:spec = {
        \ 'source': a:source,
        \ 'sink*': function('s:fzf_sink', [a:typ, l:maps]),
        \ 'options': [
        \   '--prompt', a:title . '> ',
        \   '--delimiter', '\t',
        \   '--with-nth', '1,2',
        \   '--nth', '2',
        \   '--expect', l:expect,
        \   '--preview', l:preview,
        \   '--preview-window', 'right:60%',
        \ ],
        \ }
  if l:root !=# ''
    let l:spec.dir = l:root
  endif
  call fzf#run(l:spec)
endfunction

" fzf sink*: with --expect, lines[0] is the pressed key ('' for <CR>) and the
" rest are the selected entries.
function! s:fzf_sink(typ, maps, lines) abort
  if empty(a:lines)
    return
  endif
  let l:key = a:lines[0]
  let l:selected = get(a:lines, 1, '')
  if l:selected ==# ''
    return
  endif
  let l:fields = split(l:selected, "\t")
  let l:name = get(l:fields, 1, '')
  if l:name ==# ''
    return
  endif

  if l:key ==# ''
    call specs#actions#show(l:name, a:typ)
  elseif l:key ==# s:fzf_key(a:maps.validate)
    call specs#actions#validate(l:name)
  elseif l:key ==# s:fzf_key(a:maps.status)
    call specs#actions#status(l:name)
  elseif l:key ==# s:fzf_key(a:maps.archive)
    call specs#actions#archive(l:name, v:null)
  elseif l:key ==# s:fzf_key(a:maps.new)
    call specs#actions#new_change(v:null, v:null)
  endif
endfunction
