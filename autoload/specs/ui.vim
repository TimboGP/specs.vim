" Rendering + notification helpers. The only module that opens windows/buffers.

" Notify with a consistent [specs] prefix, respecting config.notify.
" level: 'info' (default) | 'warn' | 'error'
function! specs#ui#notify(msg, ...) abort
  if !specs#config#get().notify
    return
  endif
  let l:level = a:0 >= 1 ? a:1 : 'info'
  if l:level ==# 'error'
    echohl ErrorMsg
  elseif l:level ==# 'warn'
    echohl WarningMsg
  else
    echohl None
  endif
  echomsg '[specs] ' . a:msg
  echohl None
endfunction

" Open a scratch buffer with the given lines.
" opts: { 'split'?, 'filetype'?, 'title'? }
function! specs#ui#open_scratch(lines, ...) abort
  let l:opts = a:0 >= 1 ? a:1 : {}
  execute get(l:opts, 'split', 'botright vnew')
  setlocal buftype=nofile bufhidden=wipe noswapfile
  let &l:filetype = get(l:opts, 'filetype', 'markdown')
  silent! call deletebufline('%', 1, '$')
  call setline(1, empty(a:lines) ? [''] : a:lines)
  setlocal nomodifiable
  if has_key(l:opts, 'title')
    silent! execute 'file ' . fnameescape(l:opts.title)
  endif
  " q closes the scratch window quickly.
  nnoremap <buffer><silent><nowait> q :close<CR>
  return bufnr('%')
endfunction

" Split a possibly multi-line string into a list of lines (handles v:null/empty).
function! specs#ui#to_lines(text) abort
  if a:text is v:null || a:text ==# ''
    return ['']
  endif
  return split(a:text, "\n", 1)
endfunction
