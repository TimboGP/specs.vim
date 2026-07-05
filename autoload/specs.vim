" Public entry point for specs.vim. Thin wrappers over the internal modules so
" scripts and mappings have a stable API surface.

" Configure the plugin. Optional — sensible defaults apply without it.
function! specs#setup(...) abort
  return specs#config#setup(a:0 >= 1 ? a:1 : {})
endfunction

function! specs#changes() abort
  call specs#pickers#changes()
endfunction

function! specs#specs() abort
  call specs#pickers#specs()
endfunction

function! specs#show(name) abort
  call specs#actions#show(a:name, v:null)
endfunction

function! specs#validate(name) abort
  call specs#actions#validate(a:name)
endfunction

function! specs#status(name) abort
  call specs#actions#status(a:name)
endfunction

" Create a change. Call with no argument to be prompted for a name.
function! specs#new_change(...) abort
  call specs#actions#new_change(a:0 >= 1 ? a:1 : v:null, v:null)
endfunction

function! specs#archive(name) abort
  call specs#actions#archive(a:name, v:null)
endfunction

function! specs#view() abort
  call specs#dashboard#open()
endfunction
