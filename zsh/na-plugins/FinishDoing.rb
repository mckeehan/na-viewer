#!/usr/bin/env ruby
# na:input=json
# na:output=json

# For na 1.x (the Rust version).
# Marks the selected na action @done and finishes its linked `doing` entry.
# If it is a step in a project or task tagged @projecttype(sequential), the next step gets @na.
# After the last step of such a task, or of one with @repeat, that task is left to finish. A link that opens it in
# NA Viewer goes in the file $NA_FINISH_LINK, for na-finish to open once na has changed the todo file.
require 'json'
require 'uri'

# In PATH, or where Homebrew and gem put it
def find_doing
  (ENV['PATH'].to_s.split(':') + %w[/opt/homebrew/bin /usr/local/bin]).map { |d| File.join(d, 'doing') }.find { |f| File.executable?(f) }
end
DOING = ENV['DOING_BIN'] || find_doing

# A failed exit makes na stop without changing the todo file
actions = JSON.parse($stdin.read)
abort 'FinishDoing: pick one action at a time' unless actions.length == 1

a = actions.first
if DOING && (id = a['text'][/@doing\(([^)]+)\)/, 1])
  # In the todo file's folder, as doing can have its own settings in each one
  ok = system(DOING, 'finish', '--unfinished', '--search', "na:#{id}",
              in: File::NULL, out: File::NULL,
              chdir: File.dirname(File.expand_path(a['source_file'])))
  warn 'FinishDoing: no open doing entry found for this action' unless ok
end

def sequential?(text)
  text.match?(/@projecttype\(sequential\)/i)
end

def tag?(text, *names)
  text.match?(/(?<=\s)@(#{names.join('|')})(?=[\s(]|\z)/)
end


# What is in the sequential project, or sequential or repeating task, that the finished action is a step of, as a tree.
# Nil if it isn't in one
def steps(lines, finished)
  above = lines[0...finished].each_with_index.to_a.reverse
  depth = lines[finished][/\A\s*/].length
  parents = above.select do |line, _|
    next if line.strip.empty? || line[/\A\s*/].length >= depth

    depth = line[/\A\s*/].length
    line =~ /\A\s*- / || line =~ /:(\s+@\S.*)?\z/
  end
  # The nearest one that says how its steps relate; a project ends the search
  group, at = parents.find { |line, _| tag?(line, 'projecttype', 'repeat') || line !~ /\A\s*- / }
  return unless group && (sequential?(group) || (group =~ /\A\s*- / && tag?(group, 'repeat'))) && !tag?(group, 'done', 'cancelled', 'canceled')

  top = { depth: group[/\A\s*/].length, at: at, text: group, inside: [] }
  open = [top]
  lines.each_with_index.drop(at + 1).each do |line, i|
    next if line.strip.empty?

    depth = line[/\A\s*/].length
    break if depth <= top[:depth]

    open.pop while open.last[:depth] >= depth
    task = { depth: depth, at: i, text: line, inside: [] }
    if line =~ /\A\s*- /
      open.last[:inside] << task
      open << task
    elsif line =~ /:(\s+@\S.*)?\z/
      # A project in it has its own steps
      open << task
    end
  end
  top
end

# The steps that aren't closed or waiting, in order, with subtasks before the task they belong to
def in_order(task, finished)
  task[:inside].flat_map do |t|
    next [t] if t[:at] == finished
    next [] if tag?(t[:text], 'done', 'cancelled', 'canceled', 'waiting', 'hold', 'blocked', 'maybe', 'someday')

    in_order(t, finished) + [t]
  end
end

changes = [{ 'source_file' => a['source_file'], 'line_index' => a['line_index'],
             'action' => { 'action' => 'COMPLETE', 'arguments' => [] } }]

lines = File.readlines(a['source_file'], chomp: true, encoding: 'UTF-8')
if (group = steps(lines, a['line_index']))
  order = in_order(group, a['line_index'])
  at = order.index { |t| t[:at] == a['line_index'] }
  left = at ? order[(at + 1)..] + order[0...at] : []
  name = ->(text) { text.strip.sub(/\A- /, '').sub(/:?(\s+@[[:alpha:]][\w-]*(\((\\.|[^)\\])*\))?)*\s*\z/, '') }
  # What is inside a closed step went with it
  over = group[:inside].all? { |t| t[:at] == a['line_index'] || tag?(t[:text], 'done', 'cancelled', 'canceled') }
  if left.any? && sequential?(group[:text])
    # A step tagged @na or started already is the next one. One that is deferred is still next: it shows from that day
    unless left.any? { |t| tag?(t[:text], 'na', 'started', 'doing') }
      changes << { 'source_file' => a['source_file'], 'line_index' => left.first[:at],
                   'action' => { 'action' => 'ADD_TAG', 'arguments' => ['na'] } }
      warn "Next step: #{name[left.first[:text]]}"
    end
  elsif over && group[:text] =~ /\A\s*- /
    warn "That was the last step of: #{name[group[:text]]}"
    if ENV['NA_FINISH_LINK']
      query = { file: File.expand_path(a['source_file']), line: group[:at], text: group[:text].strip }
      # Spaces as %20: a + would stay one
      File.write(ENV['NA_FINISH_LINK'], "naviewer://item?#{URI.encode_www_form(query).gsub('+', '%20')}")
    elsif tag?(group[:text], 'repeat')
      warn 'Finish it in NA Viewer, so that it repeats'
    else
      warn "To finish it too, use: na-finish #{group[:at]}"
    end
  end
end

puts JSON.generate(changes)
