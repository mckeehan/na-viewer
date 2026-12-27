#!/usr/bin/env ruby
# na:input=json
# na:output=json

# For na 1.x (the Rust version).
# Starts a `doing` entry for the selected na action and links the two
# with a shared id: @doing(id) on the action, "na:id" in the entry's note.
# Also adds @started(time), for na's own time report. Without `doing` installed, that is all it does.
require 'json'
require 'securerandom'

# In PATH, or where Homebrew and gem put it
def find_doing
  (ENV['PATH'].to_s.split(':') + %w[/opt/homebrew/bin /usr/local/bin]).map { |d| File.join(d, 'doing') }.find { |f| File.executable?(f) }
end
DOING = ENV['DOING_BIN'] || find_doing
SKIP  = %w[na doing priority start started done]

# A failed exit makes na stop without changing the todo file
actions = JSON.parse($stdin.read)
abort 'StartDoing: pick one action at a time' unless actions.length == 1

a = actions.first
id = a['text'][/@doing\(([^)]+)\)/, 1] || SecureRandom.hex(4)

title = a['text'].tr('|', '/')
SKIP.each { |t| title = title.gsub(/(?<=\A|\s)@#{t}(\([^)]*\))?(?=\s|\z)/, '') }

path = File.expand_path(a['source_file'])
name = File.basename(path, '.*')
name = File.basename(File.dirname(path)) if name.downcase == 'todo'
title = "#{title} @#{name.downcase.gsub(/[^a-z0-9_]+/, '_')}".squeeze(' ').strip

tags = []
if DOING
  # In the todo file's folder, as doing can have its own settings in each one
  ok = system(DOING, 'now', '--note', "na:#{id}", title,
              in: File::NULL, out: File::NULL, chdir: File.dirname(path))
  abort "StartDoing: #{DOING} failed, action not changed" unless ok
  warn "Doing: #{title}"
  tags << "doing(#{id})"
end
tags << "started(#{Time.now.strftime('%Y-%m-%d %H:%M')})" unless a['text'] =~ /(?<=\A|\s)@started\b/

puts JSON.generate(tags.empty? ? [] : [{ 'source_file' => a['source_file'], 'line_index' => a['line_index'],
                                         'action' => { 'action' => 'ADD_TAG', 'arguments' => tags } }])
