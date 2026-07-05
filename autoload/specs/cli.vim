" The single boundary that shells out to the `openspec` CLI.
" Everything async (job_start/channels); JSON decoding and project-root
" detection live here.

" Cache of resolved project roots keyed by starting directory. An empty-string
" value is a cached "no root found" (distinct from "not yet looked up").
let s:root_cache = {}

" Find the OpenSpec project root by walking up from `start` looking for an
" `openspec/` directory. Returns '' if none is found.
function! specs#cli#root(...) abort
  let l:start = (a:0 >= 1 && a:1 isnot v:null && a:1 !=# '') ? a:1 : expand('%:p:h')
  " Scratch/dashboard buffers have virtual names ("specs://…") whose :p:h is not
  " a real path; resolve from the working directory in that case.
  if l:start ==# '' || !isdirectory(l:start)
    let l:start = getcwd()
  endif
  if has_key(s:root_cache, l:start)
    return s:root_cache[l:start]
  endif

  " finddir with a trailing ';' searches upward from l:start.
  let l:found = finddir('openspec', l:start . ';')
  let l:root = ''
  if l:found !=# ''
    " Absolute path to the openspec dir, then its parent = project root.
    let l:abs = substitute(fnamemodify(l:found, ':p'), '[\/]\+$', '', '')
    let l:cand = fnamemodify(l:abs, ':h')
    if isdirectory(l:cand)
      let l:root = l:cand
    endif
  endif

  let s:root_cache[l:start] = l:root
  return l:root
endfunction

" Clear the root cache (call after `init`/`archive` change the project layout).
function! specs#cli#clear_cache() abort
  let s:root_cache = {}
endfunction

" --- async job plumbing -----------------------------------------------------
"
" Vim delivers stdout/stderr via out_cb/err_cb and signals completion with both
" exit_cb (carrying the exit code) and close_cb (fired once *all* output has been
" handed to the callbacks). exit_cb alone can race ahead of buffered output, so
" we wait for both before finalizing.

function! s:on_out(ctx, ch, msg) abort
  call add(a:ctx.out, a:msg)
endfunction

function! s:on_err(ctx, ch, msg) abort
  call add(a:ctx.err, a:msg)
endfunction

function! s:on_close(ctx, ch) abort
  let a:ctx.closed = 1
  call s:maybe_finish(a:ctx)
endfunction

function! s:on_exit(ctx, job, code) abort
  let a:ctx.code = a:code
  let a:ctx.exited = 1
  call s:maybe_finish(a:ctx)
endfunction

function! s:maybe_finish(ctx) abort
  if a:ctx.done || !a:ctx.closed || !a:ctx.exited
    return
  endif
  let a:ctx.done = 1

  let l:res = {
        \ 'code': a:ctx.code,
        \ 'stdout': join(a:ctx.out, "\n"),
        \ 'stderr': join(a:ctx.err, "\n"),
        \ }

  if index(a:ctx.ok_codes, a:ctx.code) < 0
    let l:err = l:res.stderr !=# '' ? l:res.stderr : ('openspec exited with code ' . a:ctx.code)
    call specs#ui#notify(trim(l:err), 'error')
    call a:ctx.cb(l:res, l:err)
    return
  endif
  call a:ctx.cb(l:res, v:null)
endfunction

" Run an openspec command asynchronously.
" args: list of arguments after the executable (e.g. ['list']).
" opts: v:null or { 'cwd'?, 'require_root'? (default 1), 'ok_codes'? (default [0]) }
" Cb:   funcref called as Cb(result, err) where result is
"       { 'code', 'stdout', 'stderr' } (or v:null) and err is a string or v:null.
function! specs#cli#run(args, opts, Cb) abort
  let l:opts = (a:opts is v:null) ? {} : a:opts
  let l:cmd = specs#config#get().cmd

  let l:cwd = get(l:opts, 'cwd', v:null)
  if l:cwd is v:null && get(l:opts, 'require_root', 1)
    let l:cwd = specs#cli#root()
    if l:cwd ==# ''
      let l:err = 'Not in an OpenSpec project — run :Specs init'
      call specs#ui#notify(l:err, 'error')
      call a:Cb(v:null, l:err)
      return
    endif
  endif

  if !executable(l:cmd)
    let l:err = printf('`%s` not found on PATH', l:cmd)
    call specs#ui#notify(l:err, 'error')
    call a:Cb(v:null, l:err)
    return
  endif

  let l:full = [l:cmd] + a:args
  let l:ctx = {
        \ 'out': [], 'err': [], 'cb': a:Cb,
        \ 'ok_codes': get(l:opts, 'ok_codes', [0]),
        \ 'closed': 0, 'exited': 0, 'done': 0, 'code': -1,
        \ }

  let l:job_opts = {
        \ 'out_cb': function('s:on_out', [l:ctx]),
        \ 'err_cb': function('s:on_err', [l:ctx]),
        \ 'close_cb': function('s:on_close', [l:ctx]),
        \ 'exit_cb': function('s:on_exit', [l:ctx]),
        \ 'mode': 'nl',
        \ }
  if l:cwd isnot v:null && l:cwd !=# '' && isdirectory(l:cwd)
    let l:job_opts.cwd = l:cwd
  endif

  call job_start(l:full, l:job_opts)
endfunction

" Run an openspec command with `--json` and decode stdout. When opts.ok_codes
" widens the accepted exit codes (e.g. validate's exit 1 for "issues found"),
" stdout is still checked for real JSON before trusting that code: a widened
" code with non-JSON stdout is reported as an error rather than swallowed.
" Cb: funcref called as Cb(data, err); data is the decoded value (or {} for the
"     documented empty-result case) or v:null on error.
function! specs#cli#run_json(args, Cb, ...) abort
  let l:opts = a:0 >= 1 ? a:1 : v:null
  let l:json_args = copy(a:args) + ['--json']
  call specs#cli#run(l:json_args, l:opts, function('s:json_handler', [a:Cb]))
endfunction

function! s:json_handler(Cb, res, err) abort
  if a:res is v:null
    call a:Cb(v:null, a:err)
    return
  endif
  let l:trimmed = trim(a:res.stdout)
  if l:trimmed =~# '^[[{]'
    try
      let l:decoded = json_decode(l:trimmed)
      call a:Cb(l:decoded, v:null)
      return
    catch
      let l:msg = 'Failed to parse openspec JSON output'
      call specs#ui#notify(l:msg, 'error')
      call a:Cb(v:null, l:msg)
      return
    endtry
  endif
  if a:err isnot v:null
    call a:Cb(v:null, a:err)
    return
  endif
  if a:res.code != 0
    let l:msg = a:res.stderr !=# '' ? trim(a:res.stderr) : ('openspec exited with code ' . a:res.code)
    call specs#ui#notify(l:msg, 'error')
    call a:Cb(v:null, l:msg)
    return
  endif
  " Some subcommands (e.g. `list --specs`) print a plain "None found" message
  " instead of JSON when the result set is empty, even with --json.
  call a:Cb({}, v:null)
endfunction
