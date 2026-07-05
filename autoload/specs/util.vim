" specs.vim — small type-coercion helpers shared across modules.
" json_decode() may hand back v:null where the nvim code assumed a list/dict
" (a JSON `null`, or a missing key surfaced via get()); these normalize that so
" callers can iterate/index without guarding every access.

function! specs#util#list(v) abort
  return type(a:v) == v:t_list ? a:v : []
endfunction

function! specs#util#dict(v) abort
  return type(a:v) == v:t_dict ? a:v : {}
endfunction
