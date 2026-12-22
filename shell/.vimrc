" ~/.vimrc - minimal clean config (inherits Kitty + Matugen terminal colors)
set nocompatible
syntax on
" Colors from the wallpaper (~/.vim/colors/matugen.vim, written by matugen)
if has('termguicolors') | set termguicolors | endif
silent! colorscheme matugen
filetype plugin indent on

" Visuals
set number
set relativenumber
set cursorline
set signcolumn=yes
set scrolloff=6
set sidescrolloff=8
set nowrap
set showcmd
set laststatus=2
set noshowmode
" mode on the accent, the rest in greys; other windows only show their file
let s:modes = {'n': 'NOR', 'i': 'INS', 'v': 'VIS', 'V': 'V-L', "\<C-v>": 'V-B', 'R': 'REP', 'c': 'CMD', 's': 'SEL', 't': 'TER'}
function! Statusline() abort
  if g:statusline_winid != win_getid() | return ' %f %m' | endif
  let m = get(s:modes, mode(), 'NOR')
  return '%#StMode# ' . m . ' %* %f %m%r%=%#StDim#%{&filetype}   %l:%c   %p%% '
endfunction
set statusline=%!Statusline()
set fillchars=vert:│,eob:\ 

" Indentation
set expandtab
set shiftwidth=2
set tabstop=2
set softtabstop=2
set smartindent
set autoindent

" Search
set ignorecase
set smartcase
set incsearch
set hlsearch

" Ergonomics
set mouse=a
set clipboard=unnamedplus
set hidden
set updatetime=250
set splitbelow
set splitright
set nobackup
set nowritebackup
set noswapfile

" Clear search highlight with Esc
nnoremap <silent> <Esc> :nohlsearch<CR><Esc>
