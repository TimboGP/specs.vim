" :Specs subcommand dispatch + completion.

let s:subcommands = ['archive', 'changes', 'diff', 'init', 'new', 'show', 'specs', 'status', 'validate', 'view']

let s:wants_names = {'show': 1, 'validate': 1, 'status': 1, 'archive': 1, 'diff': 1}

" Entry point for the :Specs user command.
" qargs: the raw <q-args> string (used for init passthrough).
" fargs: the <f-args> list (whitespace-split arguments).
function! specs#commands#dispatch(qargs, fargs) abort
  let l:sub = get(a:fargs, 0, '')
  if l:sub ==# ''
    " Default action: open the changes picker.
    call specs#pickers#changes()
    return
  endif
  let l:rest = a:fargs[1:]

  if l:sub ==# 'changes'
    call specs#pickers#changes()
  elseif l:sub ==# 'specs'
    call specs#pickers#specs()
  elseif l:sub ==# 'show'
    call specs#actions#show(get(l:rest, 0, ''), v:null)
  elseif l:sub ==# 'validate'
    call specs#actions#validate(get(l:rest, 0, ''))
  elseif l:sub ==# 'status'
    call specs#actions#status(get(l:rest, 0, ''))
  elseif l:sub ==# 'new'
    " Support both `:Specs new demo` and `:Specs new change demo`.
    let l:name = get(l:rest, 0, '') ==# 'change' ? get(l:rest, 1, '') : get(l:rest, 0, '')
    call specs#actions#new_change(l:name ==# '' ? v:null : l:name, v:null)
  elseif l:sub ==# 'archive'
    call specs#actions#archive(get(l:rest, 0, ''), v:null)
  elseif l:sub ==# 'diff'
    call specs#actions#diff(get(l:rest, 0, ''))
  elseif l:sub ==# 'view'
    call specs#dashboard#open()
  elseif l:sub ==# 'init'
    call s:init(l:rest)
  else
    call specs#ui#notify("Unknown subcommand '" . l:sub . "'. Available: " . join(s:subcommands, ', '), 'warn')
  endif
endfunction

" Pass through to `openspec init`; may require --tools, so surface completion.
function! s:init(args) abort
  let l:passthrough = ['init'] + a:args
  call specs#cli#run(l:passthrough, {'require_root': 0}, function('s:init_done'))
endfunction

function! s:init_done(res, err) abort
  if a:err is v:null && a:res isnot v:null
    call specs#cli#clear_cache()
    call specs#ui#notify('openspec init complete', 'info')
  endif
endfunction

" Completion for :Specs.
function! specs#commands#complete(arg_lead, cmd_line, cursor_pos) abort
  let l:parts = split(trim(a:cmd_line), '\s\+')
  let l:has_trailing = a:cmd_line =~# '\s$'

  " Completing the subcommand itself: 'Specs' alone, or a partial second token.
  if len(l:parts) <= 1 || (len(l:parts) == 2 && !l:has_trailing)
    return filter(copy(s:subcommands), 'stridx(v:val, a:arg_lead) == 0')
  endif

  " Second-argument completion: item names for name-taking subcommands.
  let l:sub = l:parts[1]
  if !has_key(s:wants_names, l:sub)
    return []
  endif
  return s:list_names(a:arg_lead)
endfunction

" Synchronous best-effort name lookup from `openspec list --json`.
function! s:list_names(arg_lead) abort
  let l:root = specs#cli#root()
  if l:root ==# ''
    return []
  endif
  let l:cmd = specs#config#get().cmd
  let l:out = system(printf('cd %s && %s list --json', shellescape(l:root), shellescape(l:cmd)))
  if v:shell_error != 0
    return []
  endif
  try
    let l:data = json_decode(l:out)
  catch
    return []
  endtry
  if type(l:data) != v:t_dict || !has_key(l:data, 'changes')
    return []
  endif
  let l:names = []
  for l:c in specs#util#list(l:data.changes)
    if type(l:c) == v:t_dict && has_key(l:c, 'name') && stridx(l:c.name, a:arg_lead) == 0
      call add(l:names, l:c.name)
    endif
  endfor
  return l:names
endfunction
