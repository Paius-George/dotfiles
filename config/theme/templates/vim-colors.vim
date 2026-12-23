" Colorscheme for Vim, generated from the wallpaper (edit the template in
" ~/.config/theme/templates/vim-colors.vim, not this file).
hi clear
if exists('syntax_on') | syntax reset | endif
let g:colors_name = 'wallpaper'
set background={{mode}}

let s:bg      = '{{surface}}'
let s:bg1     = '{{surface_container_low}}'
let s:bg2     = '{{surface_container}}'
let s:bg3     = '{{surface_container_high}}'
let s:fg      = '{{on_surface}}'
let s:fg2     = '{{on_surface_variant}}'
let s:dim     = '{{outline}}'
let s:line    = '{{outline_variant}}'
let s:pri     = '{{primary}}'
let s:onpri   = '{{on_primary}}'
let s:sec     = '{{secondary}}'
let s:ter     = '{{tertiary}}'
let s:err     = '{{error}}'

function! s:hi(group, fg, bg, ...) abort
  exe 'hi ' . a:group . ' guifg=' . a:fg . ' guibg=' . a:bg . ' ctermfg=NONE ctermbg=NONE gui=' . (a:0 ? a:1 : 'NONE') . ' cterm=' . (a:0 ? a:1 : 'NONE')
endfunction

call s:hi('Normal',       s:fg,   s:bg)
call s:hi('NonText',      s:line, 'NONE')
call s:hi('EndOfBuffer',  s:bg,   'NONE')
call s:hi('LineNr',       s:dim,  'NONE')
call s:hi('CursorLineNr', s:pri,  'NONE', 'bold')
call s:hi('CursorLine',   'NONE', s:bg1)
call s:hi('SignColumn',   'NONE', 'NONE')
call s:hi('VertSplit',    s:line, 'NONE')
call s:hi('StatusLine',   s:fg,   s:bg2)
call s:hi('StMode',       s:onpri, s:pri, 'bold')
call s:hi('StDim',        s:fg2,  s:bg2)
call s:hi('StatusLineNC', s:dim,  s:bg1)
call s:hi('Visual',       'NONE', s:bg3)
call s:hi('Search',       s:onpri, s:ter)
call s:hi('IncSearch',    s:onpri, s:pri)
call s:hi('MatchParen',   s:pri,  s:bg3, 'bold')
call s:hi('Pmenu',        s:fg,   s:bg2)
call s:hi('PmenuSel',     s:pri,  s:bg3, 'bold')
call s:hi('PmenuSbar',    'NONE', s:bg2)
call s:hi('PmenuThumb',   'NONE', s:dim)
call s:hi('Folded',       s:fg2,  s:bg1)
call s:hi('ErrorMsg',     s:err,  'NONE', 'bold')
call s:hi('WarningMsg',   s:ter,  'NONE')

call s:hi('Comment',      s:dim,  'NONE', 'italic')
call s:hi('Constant',     s:ter,  'NONE')
call s:hi('String',       s:ter,  'NONE')
call s:hi('Number',       s:ter,  'NONE')
call s:hi('Identifier',   s:fg,   'NONE')
call s:hi('Function',     s:pri,  'NONE')
call s:hi('Statement',    s:pri,  'NONE', 'bold')
call s:hi('Keyword',      s:pri,  'NONE', 'bold')
call s:hi('PreProc',      s:sec,  'NONE')
call s:hi('Type',         s:sec,  'NONE')
call s:hi('Special',      s:sec,  'NONE')
call s:hi('Todo',         s:onpri, s:ter, 'bold')
call s:hi('Error',        s:err,  'NONE', 'bold')
call s:hi('Title',        s:pri,  'NONE', 'bold')
call s:hi('Underlined',   s:pri,  'NONE', 'underline')
