#autoload

emulate -L zsh
setopt pipefail
setopt errreturn
setopt warncreateglobal
setopt warnnestedvar
setopt extendedglob

autoload -Uz wa val_arg opt_read slurp abort zpretty wind

local -a bat=(command bat --no-pager --plain --language=zsh --theme=Coldark-Dark)
local -A opt_args
local -a original_args=(${@})

zparseopts \
  -D \
  -E \
  -K \
  -A \
  opt_args \
  -F \
  - \
  f \
  -file \
  p \
  -pretty \
  -ignore-alias
(( ? != 0 )) && return 1

val_arg --args function_name $@ || return 1
unset function_name
local i
local rc
local ignore_alias=false
local function_name=$1
local file=false
local pretty=false
local round2=false
local result
local foundfile
local tab=$'\x09'

[[ $2 = round2 ]] && round2=true
opt_read -c file && file=$REPLY
opt_read -c pretty && pretty=$REPLY
opt_read -c ignore-alias && ignore_alias=true

if $file; then
  builtin whence -v $function_name | slurp result || true
  if ! [[ $result = "$function_name is an autoload shell function" ]]; then
    foundfile=${${${(z)result}[-1]}:P}
    if [[ -f $foundfile ]]; then
      {
        if $pretty; then
          zpretty < $foundfile
        else
          cat $foundfile
        fi
      } | ${bat}
      return $?
    fi
  else
    builtin autoload -Uz +X $function_name || true
    if ! $round2; then
      $0 $original_args round2
      return $?
    fi
  fi
  abort "File not found for function: ${(qqq)function_name:-\<empty\>}"
  return 1
else
  local -a words=($function_name)
  local -A seen=()
  local via_alias=false
  local displayed=false
  local aliasdef
  local indent
  local -a rows
  local -a tabbed

  while (( $#words )); do
    i=$words[1]
    shift words

    if ! $ignore_alias && (( $+aliases[$i] )) && (( ! $+seen[$i] )); then
      seen[$i]=1
      if [[ -t 1 ]]; then
        if wa $i; then
          aliasdef=$REPLY
        else
          rc=$?
          abort "Alias found for $i, but wa command failed"
          return $rc
        fi
      else
        aliasdef=${aliases[$i]}
        print -r -- "alias $i=${(qq)aliasdef}"
      fi
      words=(${(z)aliasdef})
      via_alias=true
      displayed=true
    elif (( $+functions[$i] )); then
      if $via_alias && [[ -t 1 ]]; then
        print -u2
        print -u2 -X 4 -n -P "${tab}%B%F{white}=\>%f%b "
        print -u2 -P "%F{cyan}%B$i%b%f%F{green} is a function:%f"
        print -u2
      fi

      indent=''
      if $via_alias && [[ -t 1 ]]; then
        indent=$tab$tab
      fi

      builtin autoload -Uz +X $i || true
      builtin whence -v -a -x2 -f $i | wind -v1 rows
      rows=(${rows:#${i} is *})
      tabbed=(${rows//#/$indent})

      print -X 4 -l -r -- $tabbed \
        | {
        if $pretty; then
          zpretty
        else
          cat
        fi
      } | $bat
      displayed=true
    fi
  done

  if ! $displayed; then
    abort "Function not found" && return 1
  fi
fi
