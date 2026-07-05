" specs.vim — a Vim wrapper for the OpenSpec CLI.
" Command registration. Kept minimal so the plugin stays load-cheap: the real
" work lives in autoload/ and is sourced only when a command runs.

if exists('g:loaded_specs')
  finish
endif
let g:loaded_specs = 1

" Async jobs, json_decode(), setbufline()/deletebufline(), win_execute() are all
" required. Vim 8.2 covers them; Neovim provides its own compatible builtins.
if !has('nvim') && (v:version < 802 || !has('patch-8.2.0'))
  echohl ErrorMsg
  echomsg 'specs.vim requires Vim >= 8.2 (or Neovim)'
  echohl None
  finish
endif

command! -nargs=* -complete=customlist,specs#commands#complete Specs
      \ call specs#commands#dispatch(<q-args>, [<f-args>])

command! SpecsHealth call specs#health#check()
