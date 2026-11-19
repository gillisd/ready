#
# readyloop — run `readyup` on repeat, and whenever it dies with a Ruby
#   "cannot load such file -- <gem> (LoadError)"
# strip that <gem> from the `gems:` list in ~/.readyfile (in place) and try again.
#
# Stops when readyup finally exits 0, or bails out (non-zero) if it fails for a
# reason other than a missing gem, or if the offending gem isn't in the file.
# Override the file with READYFILE=/path/to/file if you don't use ~/.readyfile.
readyloop() {
  emulate -L zsh
  # NB: deliberately no `errreturn` — this loop *expects* readyup to exit
  # non-zero and reacts to it, and every error path below is handled explicitly.
  setopt extendedglob pipefail
  zmodload zsh/mapfile
  zmodload -F zsh/files b:zf_rm

  local readyfile=${READYFILE:-$HOME/.readyfile}
  integer run=0 max=500
  local -a removed_gems=()

  if ! command -v readyup >/dev/null 2>&1; then
    print -u2 -P "%F{red}readyloop:%f no \`readyup\` command or function in scope"
    return 127
  fi
  if [[ ! -e $readyfile ]]; then
    print -u2 -P "%F{red}readyloop:%f no such file: $readyfile"
    return 1
  fi
  if [[ ! -w $readyfile ]]; then
    print -u2 -P "%F{red}readyloop:%f not writable: $readyfile"
    return 1
  fi

  local logf
  logf="$(mktemp "${TMPDIR:-/tmp}/readyloop.XXXXXX")" || return 1

  {
    while (( ++run <= max )); do
      print -P "%F{cyan}readyloop:%f run #$run"

      # Run readyup in a subshell under clean zsh options, so readyloop's own
      # settings can't leak into (and disturb) the user's readyup function.
      # Its output is streamed live *and* captured to $logf for parsing.
      ( emulate -L zsh; readyup ) 2>&1 | tee $logf
      integer rc=$pipestatus[1]

      if (( rc == 0 )); then
        print -P "%F{green}readyloop:%f readyup succeeded on run #$run ✔"
        if (( $#removed_gems )); then
          print -P "%F{yellow}readyloop:%f removed $#removed_gems gem(s): ${(j:, :)removed_gems}"
        fi
        return 0
      fi

      # Pull <gem> out of:  cannot load such file -- <gem> (LoadError)
      local out="$(<$logf)" gem=
      if [[ $out =~ 'cannot load such file -- ([^[:space:]]+) \(LoadError\)' ]]; then
        gem=$match[1]
      else
        print -u2 -P "%F{red}readyloop:%f readyup exited $rc with no \"cannot load such file -- … (LoadError)\" line — stopping"
        return $rc
      fi

      # Delete the `- <gem>` entry from the gems: block only, leaving every
      # other line (comments, blanks, the executables: list) byte-for-byte intact.
      local -a lines=( "${(f@)mapfile[$readyfile]}" )
      integer i target=0 in_gems=0
      local line t v
      for (( i = 1; i <= $#lines; i++ )); do
        line=$lines[i]
        if [[ $line = gems: || $line = gems:[[:space:]]* ]]; then
          in_gems=1
          continue
        fi
        # A non-indented, non-comment, non-blank line ends the gems: block.
        if (( in_gems )) && [[ -n $line && $line != [[:space:]]* && $line != '#'* ]]; then
          in_gems=0
        fi
        if (( in_gems )) && [[ $line = [[:space:]]#-[[:space:]]##* ]]; then
          t=${line##[[:space:]]#}   # drop leading indent  -> "- value"
          v=${t##-[[:space:]]#}     # drop "- "            -> "value"
          v=${v%%[[:space:]]*}      # drop any trailing space / inline comment
          if [[ $v = "$gem" ]]; then
            target=$i
            break
          fi
        fi
      done

      if (( target == 0 )); then
        print -u2 -P "%F{red}readyloop:%f gem \"$gem\" isn't in the gems: list of $readyfile — stopping"
        return 1
      fi

      lines[target]=()                     # remove just that one line
      mapfile[$readyfile]=${(F)lines}      # write the file back in place
      removed_gems+=$gem
      print -P "  %F{yellow}↳%f removed \"$gem\""
    done

    print -u2 -P "%F{red}readyloop:%f gave up after $max runs"
    return 1
  } always {
    zf_rm -f $logf
  }
}
