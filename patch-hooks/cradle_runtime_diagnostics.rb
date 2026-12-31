# Isolate optional local diagnostics from the game's normal startup. Even a
# syntax or load error in an optional module should not prevent play.
[
  'cradle_event_fastpath.rb',
  'cradle_resource_cleanup.rb',
  'cradle_allocation_cleanup.rb',
  'cradle_heap_study.rb',
  'cradle_profiler.rb',
  'cradle_audio_profiler.rb'
].each do |filename|
  begin
    load File.expand_path("scripts/preload/#{filename}", Dir.pwd)
  rescue SyntaxError, LoadError, StandardError, NotImplementedError => error
    CradleDiagnostic.log("optional #{filename} not loaded: #{error.class}: #{error.message}")
  end
end
