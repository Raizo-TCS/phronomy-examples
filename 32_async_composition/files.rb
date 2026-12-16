# frozen_string_literal: true

require "phronomy"

paths = %w[agents.rb majority.rb].map { |name| File.join(__dir__, name) }
single = Phronomy::Invocation.run_async { File.read(paths.first) }
batch = Phronomy::Invocation.run_async(paths, max_concurrency: 2) { |path| File.read(path) }
mixed = Phronomy::Invocation.run_async([
  -> { File.read(paths.first) },
  -> { File.size(paths.last) }
])

puts "Single read: #{single.wait_result.bytesize} bytes"
batch.wait_result.each do |outcome|
  raise outcome.error unless outcome.status == :completed

  contents = outcome.value
  puts "#{File.basename(paths.fetch(outcome.index))}: #{contents.bytesize} bytes"
end
read, size = mixed.wait_result
raise read.error if read.error
raise size.error if size.error
puts "Mixed operations: #{read.value.bytesize} bytes read, #{size.value} bytes reported"
