" :SpecsHealth — a diagnostic report, since Vim has no :checkhealth.

function! s:ok(msg) abort
  echohl None | echomsg '  OK    ' . a:msg | echohl None
endfunction

function! s:warn(msg) abort
  echohl WarningMsg | echomsg '  WARN  ' . a:msg | echohl None
endfunction

function! s:error(msg) abort
  echohl ErrorMsg | echomsg '  ERROR ' . a:msg | echohl None
endfunction

function! s:hint(msg) abort
  echohl Comment | echomsg '        ' . a:msg | echohl None
endfunction

function! specs#health#check() abort
  echohl Title | echomsg 'specs.vim' | echohl None

  let l:cmd = specs#config#get().cmd
  if executable(l:cmd)
    let l:out = system(shellescape(l:cmd) . ' --version')
    let l:version = v:shell_error == 0 ? trim(l:out) : 'unknown version'
    call s:ok(printf('`%s` found (%s)', l:cmd, l:version))
  else
    call s:error(printf('`%s` not found on PATH', l:cmd))
    call s:hint('Install OpenSpec: https://github.com/Fission-AI/OpenSpec')
    call s:hint('Or set cmd to an absolute path via specs#setup()')
  endif

  if exists('*fzf#run')
    call s:ok('fzf.vim is installed (pickers enabled)')
  else
    call s:warn('fzf.vim not found — :Specs changes/specs pickers are unavailable')
    call s:hint('Install junegunn/fzf.vim to enable the picker UI (:Specs view works regardless)')
  endif

  let l:root = specs#cli#root(getcwd())
  if l:root !=# ''
    call s:ok('Inside an OpenSpec project: ' . l:root)
  else
    call s:warn('Current directory is not inside an OpenSpec project')
    call s:hint('Run :Specs init to initialize one')
  endif
endfunction
