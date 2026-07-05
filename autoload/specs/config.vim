" Configuration defaults and merge logic for specs.vim.

let s:defaults = {
      \ 'cmd': 'openspec',
      \ 'notify': 1,
      \ 'picker': {
      \   'mappings': {
      \     'validate': '<C-v>',
      \     'status':   '<C-s>',
      \     'archive':  '<C-a>',
      \     'new':      '<C-n>',
      \   },
      \ },
      \ 'dashboard': {
      \   'split': 'topleft 40vsplit',
      \ },
      \ }

" The active, merged configuration. Defaults until specs#config#setup() runs.
let s:options = deepcopy(s:defaults)

" Recursively merge b over a (dicts merge key-by-key; anything else replaces).
function! s:deep_extend(a, b) abort
  let l:result = a:a
  for [l:k, l:v] in items(a:b)
    if type(l:v) == v:t_dict && has_key(l:result, l:k) && type(l:result[l:k]) == v:t_dict
      let l:result[l:k] = s:deep_extend(l:result[l:k], l:v)
    else
      let l:result[l:k] = l:v
    endif
  endfor
  return l:result
endfunction

" Return the live, merged options table.
function! specs#config#get() abort
  return s:options
endfunction

" Merge user options over the defaults. Optional — sensible defaults apply
" without it.
function! specs#config#setup(opts) abort
  let l:opts = (a:opts is v:null) ? {} : a:opts
  let s:options = s:deep_extend(deepcopy(s:defaults), l:opts)
  return s:options
endfunction
