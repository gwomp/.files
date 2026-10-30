" Keep the tmux sidebar Active list in sync with vim tabs.
" NERDTree :edit in the current tab replaces that tab's file, so Active updates.
" Tabline shows basename only (stock vim uses the path).

function! FiletreeTabLine() abort
  let l:s = ''
  for l:tab in range(1, tabpagenr('$'))
    let l:bufs = tabpagebuflist(l:tab)
    let l:bufnr = l:bufs[tabpagewinnr(l:tab) - 1]
    let l:name = fnamemodify(bufname(l:bufnr), ':t')
    if getbufvar(l:bufnr, '&buftype') !=# ''
          \ || getbufvar(l:bufnr, '&filetype') =~? 'nerdtree'
          \ || l:name =~? '^NERD_tree'
      let l:name = ''
      for l:b in l:bufs
        if getbufvar(l:b, '&buftype') !=# ''
          continue
        endif
        if getbufvar(l:b, '&filetype') =~? 'nerdtree'
          continue
        endif
        let l:cand = fnamemodify(bufname(l:b), ':t')
        if l:cand !=# ''
          let l:bufnr = l:b
          let l:name = l:cand
          break
        endif
      endfor
    endif
    if l:name ==# ''
      let l:name = '[No Name]'
    endif
    if l:tab == tabpagenr()
      let l:s .= '%#TabLineSel#'
    else
      let l:s .= '%#TabLine#'
    endif
    let l:s .= '%' . l:tab . 'T ' . substitute(l:name, '%', '%%', 'g')
    if getbufvar(l:bufnr, '&modified')
      let l:s .= ' +'
    endif
    let l:s .= ' '
  endfor
  return l:s . '%#TabLineFill#%T'
endfunction
set showtabline=2
set tabline=%!FiletreeTabLine()

if exists('g:loaded_filetree_active')
  finish
endif
let g:loaded_filetree_active = 1

let s:tabs_sh = expand('~/.tmux/filetree/tabs.sh')
let s:timer = -1
let s:last = ''

function! s:FiletreeBufPath(bufnr) abort
  if a:bufnr <= 0 || !bufexists(a:bufnr)
    return ''
  endif
  if getbufvar(a:bufnr, '&buftype') !=# ''
    return ''
  endif
  if getbufvar(a:bufnr, '&filetype') =~? 'nerdtree'
    return ''
  endif
  let l:name = bufname(a:bufnr)
  if l:name ==# '' || l:name =~# '^term://'
    return ''
  endif
  let l:path = fnamemodify(l:name, ':p')
  if l:path ==# '' || isdirectory(l:path) || !filereadable(l:path)
    return ''
  endif
  return l:path
endfunction

function! s:FiletreeTabPath(tabnr) abort
  let l:bufs = tabpagebuflist(a:tabnr)
  if empty(l:bufs)
    return ''
  endif
  let l:winnr = tabpagewinnr(a:tabnr)
  let l:path = s:FiletreeBufPath(l:bufs[l:winnr - 1])
  if l:path !=# ''
    return l:path
  endif
  for l:b in l:bufs
    let l:path = s:FiletreeBufPath(l:b)
    if l:path !=# ''
      return l:path
    endif
  endfor
  return ''
endfunction

function! s:FiletreeClearActive(...) abort
  if $TMUX ==# '' || !filereadable(s:tabs_sh)
    return
  endif
  let s:last = "\x1ecleared"
  " Must wait. job_start is killed when this vim (and its pane) exits.
  call system(join(map([s:tabs_sh, 'sync'], 'shellescape(v:val)'), ' '))
endfunction

function! s:FiletreeSyncActive(...) abort
  let s:timer = -1
  if $TMUX ==# '' || !filereadable(s:tabs_sh)
    return
  endif
  let l:paths = []
  let l:seen = {}
  for l:t in range(1, tabpagenr('$'))
    let l:path = s:FiletreeTabPath(l:t)
    if l:path ==# '' || has_key(l:seen, l:path)
      continue
    endif
    let l:seen[l:path] = 1
    call add(l:paths, l:path)
  endfor
  let l:cur = s:FiletreeBufPath(bufnr('%'))
  let l:sig = l:cur . "\x1e" . join(l:paths, "\x1e")
  if l:sig ==# s:last
    return
  endif
  let s:last = l:sig
  let l:cmd = [s:tabs_sh, 'sync']
  if l:cur !=# ''
    call add(l:cmd, '--current')
    call add(l:cmd, l:cur)
  endif
  let l:cmd += l:paths
  if has('job')
    call job_start(l:cmd)
  else
    call system(join(map(copy(l:cmd), 'shellescape(v:val)'), ' '))
  endif
endfunction

function! s:FiletreeSyncSoon(...) abort
  if exists('*timer_start')
    if s:timer != -1
      call timer_stop(s:timer)
    endif
    let s:timer = timer_start(80, function('s:FiletreeSyncActive'))
  else
    call s:FiletreeSyncActive()
  endif
endfunction

augroup FiletreeActive
  autocmd!
  autocmd BufWinEnter,BufReadPost,BufFilePost,TabEnter * call s:FiletreeSyncSoon()
  autocmd VimEnter * call s:FiletreeSyncSoon()
  " Blocking clear on exit: job_start gets killed with the pane.
  autocmd VimLeave * call s:FiletreeClearActive()
  if exists('##TabClosed')
    autocmd TabClosed * call s:FiletreeSyncSoon()
  endif
augroup END

function! s:FiletreeReveal() abort
  if $TMUX ==# '' || !filereadable(s:tabs_sh)
    return
  endif
  let l:path = s:FiletreeBufPath(bufnr('%'))
  if l:path ==# ''
    echo 'No file to reveal'
    return
  endif
  call system(join(map([s:tabs_sh, 'reveal', l:path], 'shellescape(v:val)'), ' '))
endfunction

nnoremap <silent> <leader>r :call <SID>FiletreeReveal()<CR>
