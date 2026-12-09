let s:DEBUGGERNAME = "gdb"
let s:DEBUGGERARGS = " -f --quiet --readnow -ex run "
let s:EXECUTABLE = "pygdb"
let s:EXECUTABLEARGS = "HELLO"
let s:GDBSOURCEPATHS = ["/usr/src/glibc-2.35"]
let s:CHANNELTIMEOUT = 50
let s:STARTIMMEDIATLY = 1
let s:variablesid = 0
let s:variablesbufnr = 0
let s:variablesbufname = 0
let s:assemblyid = 0
let s:assemblybufnr = 0
let s:assemblybufname = 0
let s:gdbjob = 0
let s:gdbchannel = 0
let s:gdbinputid = 0
let s:gdboutputid = 0
let s:gdboutputbufnr = 0
let s:gdbinputbufnr = 0
let s:gdbinputbufname = ''
let s:gdboutputbufname = ''
let s:parsinginfolocals = 0
let s:parsingptype = 0
let s:parsemode = 0
let s:commandhistory= []
let s:commandhistoryindex = 0
let s:lastcommand = ""
let s:pythondefs = []
let s:savedworkingdirectory = getcwd()
let s:tempsessionfile = "GDBTempSession.vim"
let s:tempcursorline = &cursorline
let s:tempsessionoptions = &sessionoptions

function! ClearGDBOutput()
  call setbufvar(s:gdboutputbufname,"&modifiable",1)
  call win_execute(s:gdboutputid,"normal ggdG")
  call setbufvar(s:gdboutputbufname,"&modifiable",0)
endfunction

function! ConsumeChannelMessages()
  let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  while len(l:message)
    let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  endwhile
endfunction

function! AddToHistory(command)
  for cmd in s:commandhistory 
    if cmd == a:command
      return
    endif
  endfor
  call add(s:commandhistory,a:command)
endfunction

function! InputSent(command)
  let l:command = a:command
  if len(l:command) < 1
    if len(s:commandhistory)
      let l:command = get(s:commandhistory,-1,"")
    else
      return
    endif
  endif
  call add(s:commandhistory,l:command)
  try
    call ch_sendraw(s:gdbjob,l:command .. "\n")
    let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
    while len(l:message)
      call AppendGDBOutput(s:gdbjob,l:message)
      let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
    endwhile
    call UpdatePC()
  catch
    call EchoErrorMessage("Error: Channel closed")
  endtry
endfunction

function! CloseAll()
  silent! call timer_stopall()
  silent! call ch_close(s:gdbjob)
  silent! call job_stop(s:gdbjob,"kill")

  call win_gotoid(s:assemblyid)
  bd!
  call win_gotoid(s:variablesid)
  bd!
  call win_gotoid(s:gdboutputid)
  bd!
  call win_gotoid(s:gdbinputid)
  bd!
  call win_gotoid(s:sourceid)
  setlocal nocursorline
  setlocal modifiable
  execute "source " .. s:savedworkingdirectory .. "/" .. s:tempsessionfile
endfunction

function! GetFileName()
  let l:filename = ""
  call ch_sendraw(s:gdbjob,"python print(gdb.selected_frame().find_sal().symtab.fullname())" .. "\n")
  let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  let l:message = substitute(l:message,"(gdb) ","","")
  let l:filename = l:message
  return l:filename
endfunction

function! GetLineNumber()
  let l:linenumber = ""
  call ch_sendraw(s:gdbjob,"python print(gdb.selected_frame().find_sal().line)" .. "\n")
  let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  let l:message = substitute(l:message,"(gdb) ","","")
  let l:linenumber = l:message
  return l:linenumber
endfunction

function! UpdatePC()
  let l:linenumber = GetLineNumber()
  let l:filename = GetFileName()
  call UpdateSourceLine(l:filename,l:linenumber)
  call InfoLocals()
  call Disassemble()
endfunction

function! Next() " next line
  call InputSent("next")
endfunction

function! StepInto() " step into
  call InputSent("step")
endfunction

function! StepOut()
  call InputSent("finish")
endfunction

function! Continue()
  call InputSent("continue")
endfunction

function! UpdateSourceLine(filename,linenumber)
  if !filereadable(a:filename)
    return
  endif
  call win_gotoid(s:sourceid)
  "execute "view " . a:filename
  execute "edit " . a:filename
  call setbufvar(bufname(),"&modifiable",1)
  setlocal cursorline
  highlight default CursorLine cterm=reverse ctermbg=darkblue
  call setpos(".",[bufnr(0),a:linenumber,1,1,1])
  normal zz
  call setbufvar(bufname(),"&modifiable",0)
  call win_gotoid(s:gdbinputid)
endfunction

function! SetBreakpointInFile(file,line)
  call ch_sendraw(s:gdbchannel,"break " . a:file . ":" . a:line
endfunction

function! GDBCloseCallback(channel)
endfunction

function! GDBExitCallback(job,exitstatus)
  " TODO: close all windows here
  call CloseAll()
endfunction

function! GDBCallback(channel,msg)
  " TODO Use this callback only for breakpoints
   call AppendGDBOutput(a:channel,a:msg)
endfunction

function! AppendGDBOutput(channel,msg)
  if !bufexists("GDBOutput")
    return
  endif
  let l:msg = a:msg
  "let l:msg = substitute(a:msg,'(gdb) ','','')
  call setbufvar(s:gdboutputbufname,"&modifiable",1)
  call appendbufline(s:gdboutputbufname,"$",l:msg)
  call setbufvar(s:gdboutputbufname,"&modifiable",0)
  call win_execute(s:gdboutputid,"normal G")
  call win_gotoid(s:gdbinputid)
endfunction

function! GetTypeDeprecated(varname)
  call ch_sendraw(s:gdbjob,"ptype " . a:varname)
  let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
endfunction

function! InfoLocals()
  if ch_status(s:gdbjob) == "fail" || ch_status(s:gdbjob) == "close"
    return
  endif
  call setbufvar(s:variablesbufname,"&modifiable",1)
  call win_execute(s:variablesid,"normal ggdG","silent")
  call ch_sendraw(s:gdbjob,"python print(Locals())" .. "\n")
  let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  while len(l:message)
    let l:message = substitute(l:message,"(gdb) ","","g")
    call appendbufline(s:variablesbufname,"$",l:message)
    let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  endwhile
  call setbufvar(s:variablesbufname,"&modifiable",0)
  call win_gotoid(s:gdbinputid)
endfunction

function! InfoLocalsDepricated()
  if ch_status(s:gdbjob) == "fail" || ch_status(s:gdbjob) == "close"
    return
  endif
  let l:vars = []
  let l:vals = []
  call ch_sendraw(s:gdbjob, "info locals" .. "\n")
  let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  if len(l:message)
    call win_execute(s:variablesid,"normal ggdG")
  else
    return
  endif
  let l:message = substitute(l:message,"(gdb) ","","g")
  while len(l:message)
    if l:message =~ ".*=.*"
      call add(l:vars,substitute(l:message," =.*","",""))
      call add(l:vals,substitute(l:message,".*=","",""))
    endif
    let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  endwhile
  let l:index = 0
  for var in l:vars
    call ch_sendraw(s:gdbjob,"ptype " . trim(var) .. "\n")
    let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
    let l:message = substitute(l:message,"(gdb) ","","g")
    let l:type = substitute(l:message,"type =\\(.*\\).*$","\\1","")
    let l:type = trim(l:type)
    " parse complex type
    if l:type =~ "{"
      let l:type = substitute(l:type," {","","")
      while len(l:message)
        if l:type =~ "}"
          break
        endif
        "call appendbufline(s:variablesbufname,"$",l:type)
        let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
      endwhile
    " simple value
    else
      call appendbufline(s:variablesbufname,"$",l:type . "  " . trim(var) . " = " . l:vals[l:index]) 
    endif
    let l:index = l:index + 1
  endfor
  call win_execute(s:variablesid,"normal G")
endfunction

function! Disassemble()
  let l:functionname = ""
  let l:functionmatch = "Dump of assembler code for function "
  let l:endmatch = "End of.*"
  call setbufvar(s:assemblybufname,"&modifiable",1)
  call win_execute(s:assemblyid,"normal ggdG")
  call ch_sendraw(s:gdbjob,"disassemble" .. "\n")
  let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  while len(l:message)
    let l:message = substitute(l:message,"(gdb) ","","")
    if len(l:message)
      if l:message =~ l:functionmatch
        let l:functionname = substitute(l:message,l:functionmatch,"","")
        let l:functionname = substitute(l:functionname,":","","g")
        "call win_gotoid(s:assemblyid)
        silent! call win_execute(s:assemblyid,"setlocal statusline=Disassembly\\ of\\ function:\\ " . l:functionname,"silent!")
        "let s:assemblybufname = bufname(winbufnr(0))
      else
        if l:message !~# l:endmatch
          if len(l:message)
            call appendbufline(s:assemblybufname,"$",l:message)
          endif
        endif
      endif
    endif
    let l:message = ch_read(s:gdbjob,{"timeout":s:CHANNELTIMEOUT})
  endwhile
  silent! call win_execute(s:assemblyid,"normal /^=>\<CR>","silent!")
  call setbufvar(s:assemblybufname,"&modifiable",0)
  call win_gotoid(s:gdbinputid)
endfunction

function! CreateWindows()
  let s:sourceid = win_getid()
  let s:sourcenr = winbufnr(0)
  let s:sourcebufname = bufname(winbufnr(0))
  call win_gotoid(s:sourceid)
  setlocal nomodifiable
  setlocal nocursorline
  highlight default CursorLine cterm=reverse ctermbg=darkblue

  botright vsplit GDBOutput
  let s:gdboutputid = win_getid()
  let s:gdboutputbufnr = winbufnr(0)
  let s:gdboutputbufname = bufname()
  setlocal nomodified
  setlocal nomodifiable
  setlocal nocursorline
  setlocal nobuflisted

  split Variables
  let s:variablesid = win_getid()
  let s:variablesbufnr = winbufnr(0)
  let s:variablesbufname = bufname(winbufnr(0))
  setlocal nomodified
  setlocal nobuflisted
  setlocal nocursorline

  5split Disassembly
  let s:assemblyid = win_getid()
  let s:assemblybufnr = winbufnr(0)
  let s:assemblybufname = bufname(winbufnr(0))
  setlocal nomodified
  setlocal nobuflisted
  setlocal nocursorline
  setlocal filetype=asm

  call win_gotoid(s:sourceid)

  rightbelow 2split GDBInput\ F1\ for\ Help
  let s:gdbinputid = win_getid()
  let s:gdbinputbufnr = winbufnr(0)
  let s:gdbinputbufname = bufname()
  "set nomodified
  setlocal nocursorline
  set dictionary=gdb.vim
  set complete+=k
  set buftype=prompt
  call prompt_setcallback(s:gdbinputbufnr,function("SendIt"))
  call win_gotoid(s:gdbinputid)
  startinsert

  for l:window in [s:sourceid,s:assemblyid,s:variablesid,s:gdboutputid,s:gdbinputid]
    call win_gotoid(l:window)
    inoremap <buffer> <F1> <ESC>:silent call KeymapHelp()<CR>
    nnoremap <buffer> <F1> :silent call KeymapHelp()<CR>
    inoremap <buffer> <F5> <ESC>:call Continue()<CR>
    nnoremap <buffer> <F5> <ESC>:call Continue()<CR>
    inoremap <silent> <buffer> <S-F5> <ESC>:silent! call CloseAll()<CR>
    nnoremap <silent> <buffer> <S-F5> :silent! call CloseAll()<CR>
    inoremap <buffer> <F7> <ESC>:call StepInto()<CR>
    nnoremap <buffer> <F7> <ESC>:call StepInto()<CR>
    inoremap <buffer> <S-F7> <ESC>:call StepOut()<CR>
    nnoremap <buffer> <S-F7> <ESC>:call StepOut()<CR>
    inoremap <buffer> <F8> <ESC>:call Next()<CR>
    nnoremap <buffer> <F8> <ESC>:call Next()<CR>
    inoremap <buffer> <F9> <ESC>:call ToggleBreakpoint()<CR>
    nnoremap <buffer> <F9> <ESC>:call ToggleBreakpoint()<CR>
    inoremap <buffer> <F12> <ESC>:call Disassemble()<CR>
    inoremap <buffer> <UP> <ESC>:call RecallHistory()<CR>
  endfor
endfunction

function! SendIt(text)
  call InputSent(a:text)
endfunction

function! KeymapHelp()
  let l:message = ""
  let l:options = {}
  let l:popup = popup_notification(l:message,l:options)
  let l:bufnr = winbufnr(l:popup)
  call appendbufline(l:bufnr,0,"F1          Show This Help")
  call appendbufline(l:bufnr,1,"F5          Continue")
  call appendbufline(l:bufnr,2,"Shift+F5    Stop Debugging")
  call appendbufline(l:bufnr,3,"F7          Step Into")
  call appendbufline(l:bufnr,4,"Shift+F7    Step Out")
  call appendbufline(l:bufnr,5,"F8          Next")
  call appendbufline(l:bufnr,6,"Commands:")
  call appendbufline(l:bufnr,7,"  n[ext]")
  call appendbufline(l:bufnr,8,"  s[tep] (Step Into")
  call appendbufline(l:bufnr,9,"  f[inish] (Step Out)")
  call appendbufline(l:bufnr,10,"  c[ontinue] (Run)")
endfunction

function! StartGDBJob()
  let s:debuggername = s:DEBUGGERNAME
  let s:debuggerargs = s:DEBUGGERARGS
  let s:programname = s:EXECUTABLE
  let s:programargs = s:EXECUTABLEARGS
  let s:jobcommand = [s:debuggername,s:debuggerargs,'--args',s:programname,s:programargs]
  let s:joboptions = {}
  "let s:joboptions['in_mode'] = "nl"
  let s:joboptions['out_mode'] = "nl"
  let s:joboptions['err_mode'] = "nl"
  "let s:joboptions['in_io'] = "pipe"
  let s:joboptions['out_io'] = "pipe"
  let s:joboptions['err_io'] = "out"
  "let s:joboptions['in_cb'] = function('GDBCallback')
  let s:joboptions['out_cb'] = function('GDBCallback')
  let s:joboptions['err_cb'] = function('GDBCallback')
  let s:joboptions['close_cb'] = function('GDBCloseCallback')
  let s:joboptions['exit_cb'] = function('GDBExitCallback')
  let s:joboptions['callback'] = function('GDBCallback')
  let s:gdbjob = job_start(s:jobcommand,s:joboptions)
  let s:gdbchannel = job_getchannel(s:gdbjob)
endfunction


function! LoadPythonCode()
let s:pythondefs =<< PYCODE
python

def Get32le(n):
  return "0b" + format(n,'b').zfill(32)

def GetBasicType(value):
    basictype = gdb.types.get_basic_type(value.type)
    if basictype.code == gdb.TYPE_CODE_PTR:
        basictype = gdb.types.get_basic_type(basictype.target())
    return basictype

def Locals():
  try:
    frame = gdb.selected_frame()
    block = frame.block()
  except:
    return ''
  result = ''
  while block and not (block.is_global or block.is_static):
    for symbol in block:
      if (symbol.is_argument or symbol.is_variable or symbol.is_constant):
        symbolvalue = gdb.parse_and_eval(symbol.name)
        symboltype = GetBasicType(symbolvalue)
        #symboltype = gdb.types.get_basic_type(symbolvalue.type)
        result = result + str(symboltype) + " "
        result = result + symbol.name 
        result = result + ' = ' 
        result = result + "" + symbolvalue.format_string() + "\n"
        #result = result + " " +  Get32le(int(symbolvalue)) + "\n"
        
    block = block.superblock
  return result

end
PYCODE

for s:pythonline in s:pythondefs
  call ch_sendraw(s:gdbjob,s:pythonline .. "\n")
endfor

endfunction " LoadPythonCode

function! Init()
  call CreateWindows()
  call StartGDBJob()
  call LoadPythonCode()
  call ch_sendraw(s:gdbjob,"start" .. "\n")
  for l:path in s:GDBSOURCEPATHS 
    call ch_sendraw(s:gdbjob,"directory " .. l:path .. "\n")
  endfor
endfunction

function! TimerFunction(timerID)
  call UpdatePC()
  call timer_stop(a:timerID)
endfunction
" ENTRY POINT
" TODO Fix this

set sessionoptions=blank,buffers,folds,globals,help,localoptions,options,resize,sesdir,slash,tabpages,terminal,unix,winpos,winsize
execute "mksession! " . s:tempsessionfile

if s:STARTIMMEDIATLY == 1
  call Init()
  call timer_start(300,"TimerFunction")
endif
