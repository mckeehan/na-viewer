# Shortcuts for na (https://github.com/ttscoff/na): na-next, na-find, na-start, na-finish and more, with completion.
# Load it as an Oh My Zsh plugin, or with: source <this folder>/na.plugin.zsh
# Then type na-help. To see your next actions each time you go to a folder, set NA_SHOW_ON_CD=1 in ~/.zshrc.

0=${${ZERO:-${0:#$ZSH_ARGZERO}}:-${(%):-%N}}
typeset -g _na_plugin_dir=${0:A:h}

fpath=($_na_plugin_dir ${fpath:#$_na_plugin_dir})
# Oh My Zsh and others start completion themselves, before or after this. If it is on already, _na has to be added to it
if (( $+functions[compdef] )); then
  autoload -Uz _na
  compdef _na na na-all na-next na-find na-start na-update na-finish na-archive na-saved na-show na-help
fi

_na_on_cd() {
  # Not in $(cd somewhere && pwd), where it would end up in the result
  if [[ -n ${NA_SHOW_ON_CD:-} && -o interactive ]] && (( ! ZSH_SUBSHELL )); then na-next; fi
}
autoload -Uz add-zsh-hook
add-zsh-hook chpwd _na_on_cd

# The todo files in this folder, in $reply. They have the extension from na's own settings
_na_files() {
  emulate -L zsh
  local rc line ext=taskpaper
  for rc in ${XDG_CONFIG_HOME:+$XDG_CONFIG_HOME/na/na.rc} ~/Library/Preferences/na/na.rc ~/.config/na/na.rc; do
    [[ -r $rc ]] || continue
    for line in ${(f)"$(<$rc)"}; do
      if [[ $line == (ext|extension):* ]]; then ext=${${${line#*:}//[\"\' ]/}#.}; fi
    done
    break
  done
  [[ -n $ext && $ext != null ]] || ext=taskpaper
  reply=(*.$ext(N))
}

# On its own it is na-next, which leaves out deferred actions. na next, typed in full, shows those too
na() {
  if (( ! $# )); then na-next; return; fi
  command na --no-pager "$@"
}

_na_doing() {
  emulate -L zsh
  local plugin=$_na_plugin_dir/na-plugins/$1.rb search=$2 num=$3 file=$4
  if [[ -z $num ]]; then
    na update --plugin "$plugin" "$search"
    return
  fi
  if [[ $num != <-> ]]; then
    print -u2 "Usage: na-${${1%Doing}:l} [number] [file]"
    return 1
  fi
  if [[ -z $file ]]; then
    local -a reply
    _na_files
    if (( $#reply != 1 )); then
      print -u2 "Found $#reply todo files here, so add a filename"
      return 1
    fi
    file=$reply[1]
  elif [[ ! -f $file ]]; then
    print -u2 "There is no file $file"
    return 1
  fi
  # na next counts lines from 0, na update from 1
  local line=$(( num + 1 ))
  if [[ "$(sed -n "${line}p" "$file")" == *@done* ]]; then
    print -u2 "Item $num is already done"
    return 1
  fi
  if [[ $1 == StartDoing && "$(sed -n "${line}p" "$file")" == *@(started|doing)\(* ]]; then
    print -u2 "Item $num is already started. To finish it, use: na-finish $num"
    return 1
  fi
  # From the file's folder, as na only changes files in the one it runs in
  ( cd -q "${file:A:h}" && na update --plugin $plugin "${file:t}:$line" )
}

_na_tomorrow() { command date -v+1d +%F 2>/dev/null || command date -d tomorrow +%F }

# The search for actions you can do now: not done or cancelled, not describing a project,
# and not deferred to a later day. Add to it with, for example: _na_open '@na and '
_na_open() {
  print -r -- "@search($1not @done and not @cancelled and not @projecttype and (not @defer or @defer < $(_na_tomorrow)))"
}

# Starts a doing entry, and tags the action @doing(id) and @started(time). Without doing, only @started
na-start() {
  _na_doing StartDoing "$(_na_open '@na and not @started and not @doing and ')" "$@"
}

# Change open actions, tagged @na or not: na-update [number or words] [options]
# With neither a number nor words, pick them from a list. For example: na-update --tag na
na-update() {
  emulate -L zsh
  local search="$(_na_open)"
  if [[ $1 == <-> ]]; then
    local -a reply
    _na_files
    if (( $#reply != 1 )); then
      print -u2 "Found $#reply todo files here, so use words from the action instead of a number"
      return 1
    fi
    # The lists count lines from 0, na update from 1
    search="$reply[1]:$(( $1 + 1 ))"
    shift
  elif [[ -n $1 && $1 != -* ]]; then
    search=$1
    shift
  fi
  na update "$search" "$@"
}

# Deferred ones are kept, so that anything you started can be finished.
# After the last step of a sequential or repeating task, NA Viewer opens to finish the task itself
na-finish() {
  emulate -L zsh
  local search='@search((@doing or @started) and not @done and not @cancelled and not @projecttype)' link ok
  # Over SSH it would open on a screen you aren't looking at
  if [[ -n $SSH_CONNECTION ]]; then
    _na_doing FinishDoing "$search" "$@"
    return
  fi
  link=$(mktemp) || return
  {
    NA_FINISH_LINK=$link _na_doing FinishDoing "$search" "$@"
    ok=$?
    # Not from the plugin, as the todo file is only changed after it
    if (( ! ok )) && [[ -s $link ]]; then
      if open -b local.na-viewer "$(<$link)" 2>/dev/null; then
        print "It is open in NA Viewer, where you can finish it"
      else
        print -u2 "NA Viewer could not be opened. Finish it there, so that it repeats if it should"
      fi
    fi
  } always {
    command rm -f -- "$link"
  }
  return $ok
}

# Find open actions, tagged @na or not: na-find [words] [options]
# Several words match in any order; quote them to match a phrase. Takes find's options, such as -d 3,
# and --all for every todo file
na-find() {
  emulate -L zsh
  local search word
  local -a all
  if (( ${@[(I)--all]} )); then
    # na find has no --all, but every known todo file has a / in its path
    all=(--in /)
    set -- "${(@)@:#--all}"
  fi
  while [[ -n $1 && $1 != -* ]]; do
    # A quotation mark would end the text early, so what is on each side of it is matched instead
    for word in ${(ps:\x22:)1}; do search+="\"$word\" and "; done
    shift
  done
  # The search goes first, as --tagged and --in would take it as one of their values
  na find --notes "$(_na_open "$search")" "$@" $all
}

# Show the open actions, tagged @na or not. Takes next's options, such as --all for every todo file
na-all() {
  na next "$(_na_open)" "$@"
}

# The same, but only those tagged @na
na-next() {
  na next "$(_na_open '@na and ')" "$@"
}

# Show everything about one action: its tags, notes, subtasks and time in doing: na-show [number] [file]
# Without a number, pick from the open actions, tagged @na or not
na-show() {
  emulate -L zsh
  local num=$1 file=$2 search="$(_na_open)" dir=. out plugin=$_na_plugin_dir/na-plugins/ShowDetails.rb
  local -a extra
  if [[ -n $num ]]; then
    if [[ $num != <-> ]] || (( $# > 2 )); then
      print -u2 "Usage: na-show [number] [file]"
      return 1
    fi
    if [[ -z $file ]]; then
      local -a reply
      _na_files
      if (( $#reply != 1 )); then
        print -u2 "Found $#reply todo files here, so add a filename"
        return 1
      fi
      file=$reply[1]
    elif [[ ! -f $file ]]; then
      print -u2 "There is no file $file"
      return 1
    fi
    # With a number it can be any action, also a done one
    file=${file:A} dir=${file:A:h} search='@search(@done or not @done)' extra=(--done)
  fi
  out=$(mktemp) || return
  {
    ( cd -q "$dir" && NA_SHOW_FILE=$out command na next --no-pager $extra --plugin "$plugin" "$search" ) </dev/null >/dev/null
    if [[ ! -s $out ]]; then print -r -- '[]' >$out; fi
    ruby "$plugin" "$out" ${num:+"$num"} ${file:+"$file"}
  } always {
    command rm -f -- "$out"
  }
}

# Run a saved search, or list them when no title is given
na-saved() {
  if (( $# )); then na saved run "$@"; else na saved list; fi
}

# Move done actions to the Archive project of their todo file
#   -n, --preview  only show what would move
#   -a, --all      do every todo file na knows, not just the ones here
na-archive() {
  emulate -L zsh
  local preview all arg file kind text answer
  for arg; do
    case $arg in
      -n|--preview) preview=1 ;;
      -a|--all) all=1 ;;
      -an|-na) preview=1 all=1 ;;
      *) print -u2 "Usage: na-archive [-n|--preview] [-a|--all]"; return 1 ;;
    esac
  done

  local -a reply files todo
  _na_files
  files=($reply)
  [[ -n $all ]] && files=(${^${(f)"$(command na todos)"}}(N))
  if (( ! $#files )); then
    [[ -n $all ]] && print -u2 "na doesn't know any todo files" || print -u2 "No todo files here. Use --all for every one na knows"
    return 1
  fi

  local -i count total=0 open=0
  for file in $files; do
    count=0
    while IFS=$'\t' read -r kind text; do
      (( count++ )) || print -P "%B${${file:t:r}//\%/%%}%b"
      print -r -- "  $text"
      [[ $kind == open ]] && { print "    ^ has open subtasks, which would stay behind"; (( open++ )) }
    done < <(awk '
      function flush() { if (held != "") print kind "\t" held; held = "" }
      { match($0, /^[ \t]*/); depth = RLENGTH; line = substr($0, depth + 1); sub(/[ \t]+$/, "", line) }
      line == "" { next }
      line ~ /^- / {
        isDone = (line " ") ~ /[ \t]@done[ \t(]/
        if (held != "" && depth <= at) flush()
        if (held != "" && !isDone) kind = "open"
        if (inArchive || !isDone) next
        flush(); held = substr(line, 3); at = depth; kind = "done"; next
      }
      line ~ /:$/ { flush(); if (!inArchive || depth <= archive) { inArchive = (line == "Archive:"); archive = depth } }
      END { flush() }' "$file")
    (( count )) && todo+=($file)
    (( total += count ))
  done

  if (( ! total )); then print "Nothing to archive"; return; fi
  if [[ -n $preview ]]; then print "$total to archive (preview, nothing moved)"; return; fi
  if (( open )); then
    read -q "answer?$open with open subtasks. Archive anyway? [y/N] " || { print "\nNothing moved"; return 1 }
    print
  fi
  # na's own count includes what is in Archive already
  for file in $todo; do command na archive --done --file "$file" </dev/null >/dev/null || return; done
  print "Archived $total"
}

# Help for the na- functions: na-help lists them, na-help add or na-help na-update explains one.
# When you add or change a na- function, change its text here too.
na-help() {
  emulate -L zsh
  local name=${${1:l}#na-} text extra
  if (( $# > 1 )); then print -u2 "Usage: na-help [function]"; return 1; fi
  case $name in
    '')
      text='NAME
    na- functions: shortcuts for na, the todo list tool

SYNOPSIS
    na-help [function]

FUNCTIONS
    na-all        Show the open actions, tagged @na or not
    na-archive    Move done actions to the Archive project
    na-find       Find open actions by words, project or tag
    na-finish     Mark an action done and finish its doing entry
    na-help       Show this list, or explain one function
    na-next       Show the open actions tagged @na
    na-saved      Run a saved search, or list them all
    na-show       Show one action with its notes and time
    na-start      Start an action and time it with doing
    na-update     Change open actions: tag, move, finish and more'
      # So that a new function without help still shows up
      for extra in ${(ok)functions[(I)na-*]}; do
        [[ $text == *"    $extra "* ]] || text+=$'\n'"    ${(r:12:)extra}  (no help written yet)"
      done
      text+='

ALSO
    na            On its own, the same as na-next: your next actions here
    cd            Shows the next actions of the folder you go to, if you
                  put NA_SHOW_ON_CD=1 in ~/.zshrc

SEE ALSO
    na-help <function>, such as na-help update
    na --help, for na itself' ;;
    all)
      text='NAME
    na-all - show the open actions, tagged @na or not

SYNOPSIS
    na-all [options]

DESCRIPTION
    Lists the actions here that you can do now. Left out are actions that
    are done, cancelled or deferred to a later day, and those describing a
    project. na-next shows only those tagged @na.

    The number shown with each action is the one na-start, na-finish,
    na-show and na-update take in the folder of its todo file.

OPTIONS
    --all                Look in every todo file na knows
    -d, --depth <n>      Also look in folders this many levels deep
    --search <words>     Only actions with these words
    --notes              Show notes too
    Other options of na next work too, except those that narrow the list
    in another way: --project, --tagged, --priority and --first-available
    are ignored. For a project or tag, use na-find.

EXAMPLES
    na-all
    na-all --all
    na-all -d 3

SEE ALSO
    na-help next, na-help find, na next --help' ;;
    archive)
      text='NAME
    na-archive - move done actions to the Archive project

SYNOPSIS
    na-archive [-n] [-a]

DESCRIPTION
    Shows the done actions in the todo files here, then moves them to the
    Archive project of the file they are in. It asks first only if one of
    them has open subtasks, which would stay behind.

OPTIONS
    -n, --preview    Only show what would move
    -a, --all        Do every todo file na knows, not just the ones here

EXAMPLES
    na-archive -n
    na-archive
    na-archive --all --preview' ;;
    find)
      text='NAME
    na-find - find open actions by words, project or tag

SYNOPSIS
    na-find [words] [options]

DESCRIPTION
    Lists the same actions as na-all, tagged @na or not, but only those
    that match.

ARGUMENTS
    words    Text to look for in the action and its tags. Capitals make no
             difference. Several words can be in any order; put quotes
             around them to find that exact phrase. The words go before
             the options, except that --all can be anywhere.

OPTIONS
    --all                  Look in every todo file na knows
    Any option of na find works too. The most useful:
    -d, --depth <n>        Also look in folders this many levels deep
    --project <project>    Only this project
    --tagged <tag>         Only actions with this tag
    --in <todo>            Look in a todo file na knows, wherever it is
    --notes                Show notes too

EXAMPLES
    na-find paint
    na-find paint --all
    na-find fence paint
    na-find "paint the fence" -d 3
    na-find --project Inbox

SEE ALSO
    na-help all, na find --help' ;;
    next)
      text='NAME
    na-next - show the open actions tagged @na

SYNOPSIS
    na-next [options]

DESCRIPTION
    Lists the actions tagged @na that you can do now. Left out are actions
    that are done, cancelled or deferred to a later day, and those
    describing a project. na-all shows those without @na too.

    na on its own does the same. To see the deferred ones too, use
    na next.

OPTIONS
    --all                Look in every todo file na knows
    -d, --depth <n>      Also look in folders this many levels deep
    --search <words>     Only actions with these words
    --notes              Show notes too
    Other options of na next work too, except those that narrow the list
    in another way: --project, --tagged, --priority and --first-available
    are ignored. For a project, use na-find.

EXAMPLES
    na-next
    na-next --all

SEE ALSO
    na-help all, na next --help' ;;
    finish)
      text='NAME
    na-finish - mark an action done and finish its doing entry

SYNOPSIS
    na-finish [number] [file]

DESCRIPTION
    Marks one action @done, and finishes the doing entry that na-start
    made for it. An action without an entry is just marked done.

    If the action is a step in a project or task that is tagged
    @projecttype(sequential), the next step gets @na, unless another step
    has it already.

    After the last step of a task that is sequential or repeats, NA Viewer
    opens it, with its steps, and asks if you want to finish the task too.
    That also makes the next one if it repeats. Over SSH you get a
    reminder instead.

ARGUMENTS
    number    The action to finish, as numbered by na or na-all. Without
              it, you pick from the ones started with na-start, even
              if they are deferred.
    file      The todo file the number is in. Needed only when the folder
              has more than one.

EXAMPLES
    na-finish
    na-finish 6
    na-finish 6 work.taskpaper

SEE ALSO
    na-help start' ;;
    help)
      text='NAME
    na-help - list the na- functions, or explain one

SYNOPSIS
    na-help [function]

ARGUMENTS
    function    The function to explain, with or without na- in front.
                For one of na'\''s own commands, such as add, you get the
                help na has for it.

EXAMPLES
    na-help
    na-help update
    na-help na-update' ;;
    saved)
      text='NAME
    na-saved - run a saved search, or list them all

SYNOPSIS
    na-saved [title]

ARGUMENTS
    title    The saved search to run. Without it, you get the list of
             titles. Put quotes around a title with spaces.

EXAMPLES
    na-saved
    na-saved in_progress

NOTES
    To save a search, add --save <title> to na find or na next.
    To delete one, use na saved delete <title>.' ;;
    show)
      text='NAME
    na-show - show one action with its notes and time

SYNOPSIS
    na-show [number] [file]

DESCRIPTION
    Shows all there is about one action: its project, tags, notes and
    subtasks, when it was started and done, and each doing entry that
    na-start made for it, with how long it took. It changes nothing.

    In the list, type to narrow it down, press Enter to show the action,
    or Esc to leave.

ARGUMENTS
    number    The action to show, as numbered by na or na-all. It can also
              be one that is done or deferred. Without it, you pick from
              the open actions here, tagged @na or not.
    file      The todo file the number is in. Needed only when the folder
              has more than one.

EXAMPLES
    na-show
    na-show 6
    na-show 6 work.taskpaper

SEE ALSO
    na-help start, na-help all' ;;
    start)
      text='NAME
    na-start - start an action and time it with doing

SYNOPSIS
    na-start [number] [file]

DESCRIPTION
    Starts a doing entry for one action, and adds two tags to the action:
    @doing(id), so that na-finish can find the entry again, and
    @started(time), for the time report of na next --done --times.
    Without doing installed, only @started is added.

ARGUMENTS
    number    The action to start, as numbered by na or na-all. Without
              it, you pick from the open actions tagged @na. Those
              deferred to a later day or already started are left out.
    file      The todo file the number is in. Needed only when the folder
              has more than one.

EXAMPLES
    na-start
    na-start 6
    na-start 6 work.taskpaper

SEE ALSO
    na-help finish' ;;
    update)
      text='NAME
    na-update - change open actions: tag, move, finish and more

SYNOPSIS
    na-update [number | words] [options]

DESCRIPTION
    Changes actions, tagged @na or not. Without options, it asks what to
    do with the ones you pick.

    In a list, press Space to mark an action, then Enter. Enter alone
    changes nothing.

ARGUMENTS
    number    The action to change, as numbered by na or na-all. Works
              only in a folder with one todo file. It can also be an
              action that is already done.
    words     Words from the action, in quotes. If several match, you
              pick from them.
    The number or words go before the options.
    Without either, you pick from the open actions here. Those deferred
    to a later day and those describing a project are left out.

OPTIONS
    Any option of na update. The most useful:
    -t, --tag <tag>          Add a tag
    -r, --untag <tag>        Remove a tag
    -p, --priority <1-5>     Set the priority; h, m and l work too
    --to <project>           Move to another project
    --note <text>            Add a note
    --replace <text>         Change the text of the action
    -f, --finish             Mark as done
    -a, --archive            Move to Archive
    --all                    Change all matches without asking

EXAMPLES
    na-update
    na-update --tag na
    na-update 6 --tag na
    na-update "Paint the fence" --to Home

SEE ALSO
    na-help all, na update --help' ;;
    *)
      if (( $+functions[na-$name] )); then
        print "na-$name has no help yet. This is what it does:\n"
        functions na-$name
        return
      fi
      # One of na's own commands or their other names, such as add
      if [[ $name =~ '^[a-z][a-z-]*$' ]] && command na --help | sed -n '/^Commands:/,/^$/p' | grep -qE "^  $name |\[alias(es)?: ([^]]*, )?${name}[],]"; then
        print "There is no na-$name function. This is na's own command, na $name:\n"
        command na $name --help
        return
      fi
      print -u2 "There is no na-$name. Use na-help to see the list"
      return 1 ;;
  esac
  # Headings are bold, as in man, unless the output goes to a file or another command
  if [[ -t 1 ]]; then print -r -- "$text" | sed $'s/^[A-Z][A-Z ]*$/\e[1m&\e[0m/'; else print -r -- "$text"; fi
}
