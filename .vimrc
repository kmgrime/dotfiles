" plug
call plug#begin()

" List your plugins here
Plug 'rose-pine/vim'
Plug 'junegunn/fzf', { 'do': { -> fzf#install() } }
Plug 'junegunn/fzf.vim'
call plug#end()

" options
set tabstop=2
set number
set relativenumber
set autoindent
set encoding=utf-8
set mouse=a
set clipboard=unnamedplus
set laststatus=2
set statusline=%f\ %m\ %r\ %=%y\ Ln\ %l,%c\ [%p%%]
set termguicolors
syntax on
let g:disable_bg = 1
let g:disable_float_bg = 1
colorscheme rosepine_moon
hi CursorLine guibg=#353148
hi Visual guibg=#524f67

" mappings
let mapleader=' '
nnoremap <leader>t :terminal<CR>
nnoremap <leader>e :Ex<CR>
nnoremap <leader>q :bd<CR>

" go to tab by number
nnoremap <leader>1 1gt
nnoremap <leader>2 2gt
nnoremap <leader>3 3gt
nnoremap <leader>4 4gt
nnoremap <leader>5 5gt
" Directory of the current file, falling back to Vim's working directory.
function! s:SearchRoot()
  let root = expand('%:p:h')
  return !empty(root) && isdirectory(root) ? root : getcwd()
endfunction

" leader + ff: Fuzzy search for files.
nnoremap <leader>ff :Files<CR>
" leader + fg: Ripgrep from the current file's directory.
function! s:RgHere()
  call fzf#vim#grep(
        \ 'rg --column --line-number --no-heading --color=always --smart-case -- "" ' . shellescape(s:SearchRoot()),
        \ fzf#vim#with_preview(), 0)
endfunction
nnoremap <leader>fg :call <SID>RgHere()<CR>
