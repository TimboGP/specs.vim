# specs.vim

A Vim wrapper for the [OpenSpec](https://github.com/Fission-AI/OpenSpec) CLI — drive
spec-driven development without leaving your editor. Browse changes and specs in an
[fzf](https://github.com/junegunn/fzf.vim) picker or a persistent, undotree-style
navigable dashboard, validate and inspect artifact status, and create and archive
changes.

The plugin is a thin wrapper: it shells out to `openspec` (asynchronously, via
`job_start()`), parses its `--json` output, and renders it. It owns no spec logic of
its own.

> This is a Vimscript port of [specs.nvim](https://github.com/TimboGP/specs.nvim).
> It keeps the same command surface and behaviour; the Telescope pickers are
> replaced by fzf, and `:checkhealth` by `:SpecsHealth` (Vim has no health API).

## Requirements

- Vim **≥ 8.2** (needs `job_start()`, `json_decode()`, `setbufline()`,
  `win_execute()`). Neovim also works.
- The [`openspec`](https://github.com/Fission-AI/OpenSpec) CLI on your `PATH`.
- [fzf.vim](https://github.com/junegunn/fzf.vim) — **optional**, but required for the
  `changes`/`specs` list pickers. Everything else (the dashboard, `:Specs` actions)
  works without it.

## Install

### vim-plug

```vim
Plug 'junegunn/fzf'
Plug 'junegunn/fzf.vim'   " optional, enables the pickers
Plug 'TimboGP/specs.vim'
```

### Vim packages (built-in)

```sh
git clone https://github.com/TimboGP/specs.vim \
  ~/.vim/pack/plugins/start/specs.vim
```

Then, optionally, in your `vimrc`:

```vim
call specs#setup({
      \ 'cmd': 'openspec',
      \ })
nnoremap <leader>oc :Specs changes<CR>
nnoremap <leader>os :Specs specs<CR>
```

`specs#setup()` is optional — sensible defaults apply without it.

## Usage

### `:Specs` command

| Command | Action |
|---------|--------|
| `:Specs` / `:Specs changes` | Open the **changes** picker |
| `:Specs specs` | Open the **specs** picker |
| `:Specs show <name>` | Show a change/spec as markdown in a scratch buffer |
| `:Specs validate [name\|all]` | Validate one item, or all with no arg — issues open in the quickfix list |
| `:Specs status <name>` | Artifact completion checklist for a change |
| `:Specs new [name]` | Create a change (prompts if no name), then open its first artifact |
| `:Specs archive <name>` | Archive a change (asks to confirm) |
| `:Specs diff <name>` | Diff a change's proposed spec deltas against the current specs |
| `:Specs view` | Open the navigable changes/specs dashboard |
| `:Specs init [args]` | Pass through to `openspec init` |

Subcommands and change names tab-complete.

`:Specs new` doesn't stop at creating the change directory: it opens the first
ready artifact (normally `proposal.md`) in a new tab, seeded from the active
schema's template (via `openspec templates`) so you land on a filled-in skeleton
instead of a blank file.

`:Specs diff <name>` opens one tab per capability the change touches, each a Vim
diff (`vert diffsplit`) between the current `openspec/specs/<capability>/spec.md`
and the change's proposed `openspec/changes/<name>/specs/<capability>/spec.md`. A
capability that doesn't exist yet just diffs against an empty buffer, showing the
whole delta as added.

### Dashboard

`:Specs view` opens a persistent, collapsible tree panel over changes and specs —
undotree-style navigation instead of a one-shot printout. It stays open until you
close it.

| Key | Action |
|-----|--------|
| `<CR>` | Change/spec: open/update the preview pane. Section/tasks: toggle expand/collapse. Task: toggle its checkbox |
| `o` / `<Tab>` | Toggle expand/collapse of the node under the cursor |
| `d` | On a change: open its spec delta diff (see `:Specs diff` above) |
| `R` | Refresh from the CLI (keeps expand state) |
| `q` | Close the dashboard and its preview pane |

Expanding a change lazily fetches its artifact checklist (`openspec status --change`).
Once unblocked, the `tasks` artifact expands further into its individual `- [ ]`
checkboxes — toggling one edits and saves `tasks.md` directly (through an
already-open buffer for it, if there is one) without leaving the dashboard.
The `validate`/`status`/`archive`/`new` picker mappings (below) also work here, on
whichever change/spec is under the cursor.

### fzf pickers

`:Specs changes` and `:Specs specs` open an fzf window (when fzf.vim is installed).
The right-hand preview pane shows the rendered `openspec show` markdown for the
highlighted item.

| Key | Action |
|-----|--------|
| `<CR>` | Open full markdown detail in a split |
| `<C-v>` | Validate the selected item |
| `<C-s>` | Show artifact status |
| `<C-a>` | Archive the selected change (confirm) |
| `<C-n>` | Create a new change |

## Configuration

`specs#setup()` is optional. Defaults:

```vim
call specs#setup({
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
      \ })
```

| Key | Meaning |
|-----|---------|
| `cmd` | Executable name or absolute path to the openspec binary. |
| `notify` | When `0`, silences all `[specs]` notifications. |
| `picker.mappings` | In-picker/dashboard action keys (fzf keys are translated automatically). |
| `dashboard.split` | The window command that hosts the changes/specs tree panel. |

## Health

```
:SpecsHealth
```

Reports whether the `openspec` binary is found (and its version), whether fzf.vim is
available, and whether the current directory is inside an OpenSpec project (an
`openspec/` directory found by walking up from the current buffer).

## Vimscript API

```vim
call specs#changes()               " open the changes picker
call specs#specs()                 " open the specs picker
call specs#show('add-user-auth')   " markdown detail
call specs#validate('add-user-auth')
call specs#status('add-user-auth')
call specs#new_change('my-change') " or specs#new_change() to be prompted
call specs#archive('add-user-auth')
call specs#view()                  " open the dashboard
```

## License

MIT
