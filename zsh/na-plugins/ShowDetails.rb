#!/usr/bin/env ruby
# na:input=json
# na:output=json

# For na 1.x (the Rust version). Used by the na-show function in na.plugin.zsh.
# Shows everything about one action: its tags, notes, subtasks and time in doing.
# It never changes the todo file. na doesn't pass on what a plugin prints, so this runs twice:
#   by na, as a plugin of na next: keeps the listed actions in the file $NA_SHOW_FILE
#   by na-show: ShowDetails.rb <that file> [number] [todo file], to pick one and show it
require 'json'
require 'open3'
require 'time'

# In PATH, or where Homebrew and gem put it
def find_doing
  (ENV['PATH'].to_s.split(':') + %w[/opt/homebrew/bin /usr/local/bin]).map { |d| File.join(d, 'doing') }.find { |f| File.executable?(f) }
end
DOING = ENV['DOING_BIN'] || find_doing

if ARGV.empty?
  actions = $stdin.read
  File.write(ENV['NA_SHOW_FILE'], actions) if ENV['NA_SHOW_FILE']
  puts actions
  exit
end

COLOR = $stdout.tty?
def bold(text)
  COLOR ? "\e[1m#{text}\e[0m" : text
end

def dim(text)
  COLOR ? "\e[2m#{text}\e[0m" : text
end

def plain(text)
  text.gsub(/\\(?=[^\w\s])/, '')
end


def parse(time)
  Time.parse(time) if time.to_s =~ /\d/
rescue ArgumentError
  nil
end

def length(seconds)
  minutes = [(seconds / 60).round, 0].max
  minutes < 60 ? "#{minutes}m" : "#{minutes / 60}h #{minutes % 60}m"
end

TAG = /(?<=\A|\s)@([[:alpha:]][\w-]*)(?:\(((?:\\.|[^)\\])*)\))?(?=\s|\z)/

def title(action)
  plain(action['text'].gsub(TAG, '').squeeze(' ').strip)
end


# The action to show: the one with this number, or picked from a list
def choose(actions, number, file)
  if number
    actions = actions.select { |a| File.realpath(a['source_file']) == File.realpath(file) } if file
    return actions.find { |a| a['line_index'] == number.to_i } || abort("There is no action with number #{number}")
  end
  abort 'No open actions here' if actions.empty?

  several = actions.map { |a| a['source_file'] }.uniq.length > 1
  lines = actions.each_with_index.map do |a, i|
    place = a['project_chain'].join(' > ')
    place = "#{File.basename(a['source_file'], '.*')}: #{place}" if several
    started = a['tags'].include?('@started') || a['tags'].include?('@doing')
    "#{i}\t#{a['line_index']}  #{title(a)}  [#{place}]#{'  (started)' if started}"
  end
  picked, status = Open3.capture2('fzf', '--delimiter=\t', '--with-nth=2..', '--no-multi', '--reverse',
                                  '--height=60%', '--prompt=Show: ', stdin_data: lines.join("\n"))
  exit status.exitstatus || 1 unless status.success?
  actions[picked.to_i]
rescue Errno::ENOENT
  abort 'To pick from a list, install fzf. Or give a number: na-show 6'
end

# The lines below the action that belong to it, as [notes, subtasks]
def below(action)
  lines = File.readlines(action['source_file'], chomp: true, encoding: 'UTF-8')
  at = lines[action['line_index']][/\A\s*/].length
  lines = lines.drop(action['line_index'] + 1).take_while { |l| l.strip.empty? || l[/\A\s*/].length > at }
  lines.pop while lines.any? && lines.last.strip.empty?
  notes = lines.take_while { |l| l !~ /\A\s*- / }
  [notes, lines.drop(notes.length)].map do |part|
    least = part.reject { |l| l.strip.empty? }.map { |l| l[/\A\s*/].length }.min || 0
    part.map { |l| plain(l[least..] || '').gsub("\t", '    ') }
  end
end

# Runs doing in the todo file's folder, as it can have its own settings in each one. Nil if it fails.
def doing(folder, *args)
  out, status = Open3.capture2(DOING, *args, stdin_data: '', err: File::NULL, chdir: folder)
  out if status.success?
end

# The dated files that `doing rotate` moved the action's entries to
def rotated(folder, link)
  path = doing(folder, 'config', 'get', '--output', 'raw', 'doing_file').to_s.strip
  return [] if path.empty?

  log = File.expand_path(path, folder)
  ext = File.extname(log)
  name = /\A#{Regexp.escape(File.basename(log, ext))}_\d{4}-\d\d-\d\d#{Regexp.escape(ext)}\z/
  Dir.children(File.dirname(log)).grep(name).sort.map { |f| File.join(File.dirname(log), f) }
     .select { |f| File.binread(f).include?(link) }
rescue SystemCallError
  []
end

# The doing entries that na-start made for the action, or nil if doing can't be asked
def entries(action, id)
  folder = File.dirname(action['source_file'])
  link = "na:#{id}"
  query = ['search', '--exact', '--output', 'json', link]
  current = Thread.new { doing(folder, *query) }
  current.report_on_exception = false
  older = rotated(folder, link).map { |f| doing(folder, '--doing_file', f, *query) }
  [current.value, *older].flat_map do |out|
    return nil unless out

    out.strip.empty? ? [] : JSON.parse(out)['items']
  end.select { |e| e['note'].to_s.lines.map(&:strip).include?(link) }.uniq.sort_by { |e| e['date'] }
rescue SystemCallError, JSON::ParserError
  nil
end

def span(from, to)
  day = '%a %Y-%m-%d'
  return "#{from.strftime("#{day} %H:%M")} - now" unless to

  same = from.to_date == to.to_date
  "#{from.strftime("#{day} %H:%M")} - #{to.strftime(same ? '%H:%M' : "#{day} %H:%M")}"
end

def section(name, lines)
  return if lines.empty?

  puts '', bold(name)
  lines.each { |l| puts l.empty? ? '' : "  #{l}" }
end

action = choose(JSON.parse(File.read(ARGV[0])), ARGV[1], ARGV[2])
tags = action['text'].scan(TAG).to_h { |name, value| [name.downcase, value && plain(value)] }
started = parse(tags['started'])
done = parse(tags['done'])

state = if tags.key?('cancelled') then 'Cancelled'
        elsif tags.key?('done') then 'Done'
        elsif tags.key?('started') || tags.key?('doing') then 'Started'
        else 'Open'
        end
puts bold(title(action))
rows = [['Status', state], ['Project', action['project_chain'].join(' > ')],
        ['File', "#{action['source_file'].sub(/\A#{Regexp.escape(Dir.home)}(?=\/)/, '~')}, number #{action['line_index']}"]]
# These have their own place
rest = tags.reject { |name, _| %w[started done doing].include?(name) }
rows << ['Tags', rest.map { |name, value| value ? "@#{name}(#{value})" : "@#{name}" }.join(' ')]
rows.each { |name, value| puts "  #{dim(name.ljust(8))} #{value}" unless value.empty? }

notes, subtasks = below(action)
section('Notes', notes)
section('Subtasks', subtasks.map do |l|
  l.sub(/\A(\s*)- /) { "#{$1}#{l.match?(/\s@done\b/) ? '[x]' : '[ ]'} " }
end)

time = []
time << "Started  #{tags['started']}" if tags['started']
time << "Done     #{tags['done']}" if tags['done']
log = DOING && tags['doing'] ? entries(action, tags['doing']) : []
if log.nil?
  time << "The entries in doing could not be read"
elsif log.any?
  spans = log.map { |e| [parse(e['date']), parse(e['end_date']), e] }
  total = 0
  time << '' if time.any?
  spans.each do |from, to, entry|
    total += (to || Time.now) - from
    time << "#{span(from, to)}  #{length((to || Time.now) - from)}#{'  (running)' unless to}"
    entry['note'].to_s.lines.map(&:strip).reject { |l| l.empty? || l == "na:#{tags['doing']}" }
                 .each { |l| time << "    #{l}" }
  end
  time << "Total  #{length(total)}" if spans.length > 1
elsif started
  # Without entries, the tags are all there is to go by
  time << (done ? "Took     #{length(done - started)}" : "So far   #{length(Time.now - started)}")
end
time << 'No time recorded' if time.empty?
section('Time', time)
