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
set statusline=\ %f\ %m%r%=%y\ \ %l:%c\ \ %p%%\ 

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
