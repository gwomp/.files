" -----------------------------
" NERDTree Settings
" -----------------------------
" Disable netrw to avoid conflicts
let g:loaded_netrw       = 1
let g:loaded_netrwPlugin = 1

" NERDTree preferences
let g:NERDTreeWinSize      = 30        " Width of the sidebar
let g:NERDTreeWinPos       = "left"    " Always open on the left
let g:NERDTreeShowHidden   = 1         " Show hidden files
let g:NERDTreeQuitOnOpen   = 0         " Don't close tree on file open

" Ctrl+n toggles NERDTree
nnoremap <C-n> :NERDTreeToggle<CR>

" TabEnter used to run NERDTreeMirror then wincmd H. Mirror is a no-op when
" this tab already owns the tree (the usual case), so H moved the FILE to
" the far left and NERDTree ended up on the right. Only move the tree win.
function! s:NERDTreeKeepLeft() abort
  if !exists('t:NERDTreeBufName')
    return
  endif
  let l:tree = bufwinnr(t:NERDTreeBufName)
  if l:tree == -1
    return
  endif
  let l:leftmost = 1
  let l:col = 9999
  for l:w in range(1, winnr('$'))
    let l:c = win_screenpos(l:w)[1]
    if l:c < l:col
      let l:col = l:c
      let l:leftmost = l:w
    endif
  endfor
  if l:leftmost == l:tree
    return
  endif
  let l:cur = bufnr('%')
  execute l:tree . 'wincmd w'
  wincmd H
  execute 'vertical resize' g:NERDTreeWinSize
  let l:back = bufwinnr(l:cur)
  if l:back != -1 && l:back != winnr()
    execute l:back . 'wincmd w'
  endif
endfunction

augroup NERDTreeLayout
  autocmd!
  autocmd BufEnter * if winnr('$') == 1 && &filetype == 'nerdtree' | quit | endif
  autocmd VimEnter * if argc() == 0 | NERDTree | wincmd p | endif
  autocmd TabEnter * call s:NERDTreeKeepLeft()
augroup END
