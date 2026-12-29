# Read-only audio-call diagnostics; no mixing, decoding, pausing, replaying,
# stopping, device switching, or changing any audio parameter. File lengths
# are measured offline by ffprobe, not by the game during playback.
module CradleAudioProfiler
  ENABLE_PATH = File.expand_path('cradle-audio-profile-enabled.txt', Dir.pwd)
  MANIFEST = File.expand_path('diagnostics/audio-assets.tsv', Dir.pwd)
  @enabled = File.file?(ENABLE_PATH) && File.file?(File.expand_path('cradle-profile-enabled.txt', Dir.pwd))
  @assets = {}
  @aliases = {}
  @buffer = []
  @overflow = Hash.new(0)
  @overflow_other = 0
  @requested = {}
  @se_estimates = []
  @last_se = {}
  @methods = []
  @query_failed = {}
  @max_buffer = 400
  @max_estimates = 256
  @counts = Hash.new(0)

  def self.enabled?
    @enabled
  end

  def self.text(value)
    string = value.to_s
    if string.encoding == Encoding::ASCII_8BIT
      candidate = string.dup.force_encoding('UTF-8')
      string = candidate if candidate.valid_encoding?
    end
    string.encode('UTF-8', invalid: :replace, undef: :replace).gsub(/[\t\r\n]/, ' ')
  end

  def self.path_key(value)
    text(value).gsub(/\\/, '/').sub(/\A\.\//, '').downcase
  end

  def self.load_manifest
    return unless File.file?(MANIFEST)
    File.foreach(MANIFEST, encoding: 'UTF-8').with_index do |line, i|
      next if i == 0
      path, status, duration, codec, rate, channels, bytes, loop_start, loop_length, loop_end = line.chomp.split("\t", -1)
      next unless path && status
      entry = { asset: path, metadata_status: status, codec: codec, sample_rate: rate, channels: channels,
        file_bytes: bytes, duration_s: (Float(duration) rescue nil), loop_start: loop_start,
        loop_length: loop_length, loop_end: loop_end }
      key = path_key(path)
      @assets[key] = entry
      base = key.sub(/\.[^.\/]+\z/, '')
      (@aliases[base] ||= []) << entry
    end
  end

  def self.asset_info(path)
    key = path_key(path)
    return @assets[key] if @assets.key?(key)
    entries = @aliases[key]
    return entries[0] if entries && entries.length == 1
    return { metadata_status: 'ambiguous_extension', candidate_count: entries.length } if entries && entries.length > 1
    { metadata_status: 'not_in_local_manifest' }
  end

  def self.line(kind, fields)
    prefix = "#{Time.now.strftime('%Y-%m-%dT%H:%M:%S%z')}\t#{kind}"
    parts = fields.map do |key, value|
      value = format('%.3f', value) if value.is_a?(Float)
      "#{key}=#{text(value)}"
    end
    ([prefix] + parts).join("\t")
  end

  def self.disable(error)
    @enabled = false
    CradleDiagnostic.log("audio profiler: disabled: #{error.class}: #{error.message}")
  rescue StandardError, NotImplementedError
  end

  def self.context(kind, owner)
    old = Thread.current[:cradle_audio_event_context]
    Thread.current[:cradle_audio_event_context] = {
      event_kind: kind, event_map: owner.instance_variable_get(:@map_id),
      event_id: (owner.instance_variable_get(:@event_id) || owner.instance_variable_get(:@id)),
      event_index: owner.instance_variable_get(:@index)
    }
    old
  rescue StandardError, NotImplementedError
    nil
  end

  def self.restore_context(old)
    Thread.current[:cradle_audio_event_context] = old
  rescue StandardError, NotImplementedError
  end

  def self.prepare(method, args)
    return unless @enabled
    now = CradleProfiler.clock
    channel, action = method.to_s.split('_', 2)
    scene, map = CradleProfiler.scene_context
    fields = { elapsed_s: now - @started, scene: scene, map: map, channel: channel, action: action,
      frame: (Graphics.frame_count rescue nil) }
    event = Thread.current[:cradle_audio_event_context]
    fields.merge!(event) if event
    if action == 'play'
      path = text(args[0])
      volume = args.length > 1 ? args[1] : 100
      pitch = args.length > 2 ? args[2] : 100
      fields.merge!(path: path, volume: volume, pitch: pitch)
      fields[:start_position_ms] = args.length > 3 ? args[3] : 0 if %w[bgm bgs].include?(channel)
      info = asset_info(path)
      fields.merge!(info)
      duration = info[:duration_s]
      if duration && pitch.is_a?(Numeric) && pitch > 0
        fields[:estimated_pitch_adjusted_s] = duration * 100.0 / pitch
      end
      fields[:looping_channel] = %w[bgm bgs].include?(channel)
    elsif action == 'fade'
      fields[:fade_ms] = args[0]
    end
    if @buffer.size < @max_buffer
      source = caller_locations(2, 5)
      fields[:callers] = source.map { |loc| "#{loc.path}:#{loc.lineno}:#{loc.base_label}" }.join(' | ') if source
    end
    [now, fields, CradleProfiler.clock]
  rescue StandardError, NotImplementedError => error
    disable(error)
    nil
  end

  def self.expire_se(now)
    @se_estimates.delete_if { |entry| entry[1] <= now }
  end

  def self.track_request(now, fields)
    channel, action = fields[:channel], fields[:action]
    old = @requested[channel]
    if old && channel != 'se'
      fields[:previous_path] = old[:path]
      fields[:previous_requested_age_s] = now - old[:start_at]
    end
    if channel == 'se'
      expire_se(now)
      if action == 'play'
        key = path_key(fields[:path])
        fields[:estimated_same_se_overlap_before] = @se_estimates.count { |entry| entry[0] == key }
        fields[:estimated_se_voices_before] = @se_estimates.length
        previous = @last_se.delete(key)
        fields[:same_se_gap_ms] = (now - previous) * 1000.0 if previous
        @last_se[key] = now
        @last_se.shift while @last_se.size > 256
        if fields[:estimated_pitch_adjusted_s]
          @se_estimates << [key, now + fields[:estimated_pitch_adjusted_s]]
          if @se_estimates.size > @max_estimates
            @se_estimates.shift
            @counts['se_estimate_evictions'] += 1
          end
        end
      elsif action == 'stop'
        fields[:estimated_se_voices_before] = @se_estimates.length
        @se_estimates.clear
      end
    elsif action == 'play'
      @requested[channel] = { path: fields[:path], pitch: fields[:pitch], start_at: now,
        duration_s: fields[:estimated_pitch_adjusted_s], status: 'play_requested' }
    elsif action == 'stop'
      @requested.delete(channel)
    elsif action == 'fade' && old
      old[:status] = 'fade_requested'
      fade = fields[:fade_ms]
      old[:fade_expected_end] = now + fade / 1000.0 if fade.is_a?(Numeric) && fade >= 0
    end
  end

  def self.finish(ticket, successful, error)
    return unless ticket && @enabled
    now, fields, dispatch_at = ticket
    fields[:probe_prepare_ms] = (dispatch_at - now) * 1000.0
    fields[:call_ms] = (CradleProfiler.clock - dispatch_at) * 1000.0
    fields[:returned] = successful
    fields[:raised] = error.class if !successful && error
    @counts["#{fields[:channel]}_#{fields[:action]}"] += 1
    @counts['raised_calls'] += 1 unless successful
    # The game's own wrapper may handle an error internally. 'returned'
    # does not imply the decoder played the sound or that it was audible.
    track_request(now, fields) if successful
    if @buffer.size < @max_buffer
      @buffer << line('AUDIO_CALL', fields)
    else
      key = [fields[:map], fields[:channel], fields[:action], fields[:path]]
      if @overflow.key?(key) || @overflow.size < 64
        @overflow[key] += 1
      else
        @overflow_other += 1
      end
    end
  rescue StandardError, NotImplementedError => error
    disable(error)
  end

  def self.position(channel)
    method = "#{channel}_pos"
    return if @query_failed[channel] || !Audio.respond_to?(method)
    Audio.public_send(method)
  rescue StandardError, NotImplementedError => error
    @query_failed[channel] = error.class.to_s
    nil
  end

  def self.flush(reason = 'interval')
    return unless @enabled && @log_path
    now = CradleProfiler.clock
    expire_se(now)
    scene, map = CradleProfiler.scene_context
    fields = { elapsed_s: now - @started, reason: reason, scene: scene, map: map,
      estimated_unexpired_se_requests: @se_estimates.length, buffered_calls: @buffer.length }
    @counts.each { |key, count| fields["calls_#{key}"] = count }
    %w[bgm bgs me].each do |channel|
      state = @requested[channel]
      if state
        status = state[:status]
        if state[:fade_expected_end] && now >= state[:fade_expected_end]
          status = 'fade_expected_complete'
        elsif channel == 'me' && state[:duration_s] && now - state[:start_at] >= state[:duration_s]
          status = 'one_shot_expected_complete'
        end
        fields["#{channel}_requested_path"] = state[:path]
        fields["#{channel}_requested_age_s"] = now - state[:start_at]
        fields["#{channel}_request_state"] = status
      else
        fields["#{channel}_request_state"] = 'no_play_request_tracked'
      end
      # Don't call a native audio-position query during runtime shutdown.
      if channel != 'me' && reason != 'exit'
        fields["#{channel}_position_ms"] = position(channel)
        fields["#{channel}_position_error"] = @query_failed[channel] if @query_failed[channel]
      end
    end
    File.open(@log_path, 'a:UTF-8') do |file|
      @buffer.each { |record| file.puts(record) }
      @overflow.each do |(map_id, channel, action, path), count|
        file.puts(line('AUDIO_OVERFLOW', {elapsed_s: now - @started, map: map_id, channel: channel, action: action, path: path, count: count}))
      end
      file.puts(line('AUDIO_OVERFLOW', {elapsed_s: now - @started, other: @overflow_other})) if @overflow_other > 0
      file.puts(line('AUDIO_STATE', fields))
    end
    @buffer.clear
    @overflow.clear
    @overflow_other = 0
    @counts.clear
  rescue StandardError, NotImplementedError => error
    disable(error)
  end

  def self.install_audio_hooks
    hook = Module.new
    %i[bgm_play bgm_stop bgm_fade bgs_play bgs_stop bgs_fade me_play me_stop me_fade se_play se_stop].each do |method|
      next unless Audio.respond_to?(method)
      hook.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
        def #{method}(*args, &block)
          ticket = CradleAudioProfiler.prepare(#{method.inspect}, args)
          success = false
          begin
            result = super(*args, &block)
            success = true
            result
          ensure
            CradleAudioProfiler.finish(ticket, success, $!)
          end
        end
      RUBY
      @methods << method
    end
    Audio.singleton_class.prepend(hook)
  end

  def self.install_event_hooks
    if defined?(Game_Interpreter)
      hook = Module.new
      [241, 242, 244, 245, 246, 249, 250, 251].each do |code|
        name = "command_#{code}"
        next unless Game_Interpreter.method_defined?(name) || Game_Interpreter.private_method_defined?(name)
        hook.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
          def #{name}
            return super unless CradleAudioProfiler.enabled?
            previous = CradleAudioProfiler.context(#{code}, self)
            begin
              super
            ensure
              CradleAudioProfiler.restore_context(previous)
            end
          end
        RUBY
        hook.send(:private, name) if Game_Interpreter.private_method_defined?(name)
      end
      Game_Interpreter.prepend(hook)
    end
    if defined?(Game_Character) && Game_Character.method_defined?(:process_move_command)
      Game_Character.prepend(MoveRouteHook)
    end
  end

  module MoveRouteHook
    def process_move_command(command)
      return super unless CradleAudioProfiler.enabled? && command.code == 44
      previous = CradleAudioProfiler.context('move_route_se', self)
      begin
        super
      ensure
        CradleAudioProfiler.restore_context(previous)
      end
    end
  end

  def self.install
    return unless @enabled && defined?(Audio) && defined?(CradleProfiler) && CradleProfiler.enabled?
    load_manifest
    @started = CradleProfiler.clock
    @log_path = File.expand_path("diagnostics/cradle-audio-#{Time.now.strftime('%Y%m%d-%H%M%S')}-#{Process.pid}.log", Dir.pwd)
    # Verify normalization and duration lookup on the local manifest without
    # playing a sound or triggering an audio backend call.
    if !@assets.empty?
      sample = @assets.values.first
      raise 'audio manifest lookup failed' unless asset_info(sample[:asset])[:asset] == sample[:asset]
    end
    install_audio_hooks
    install_event_hooks
    File.open(@log_path, 'a:UTF-8') do |file|
      file.puts(line('START', {pid: Process.pid, metadata_entries: @assets.size, hooked_methods: @methods.join(','),
        note: 'requests/estimated durations only; BGM/BGS positions optional; no mixer voice status or audio output capture'}))
    end
    CradleDiagnostic.log("audio profiler: enabled: #{@log_path}; metadata=#{@assets.size}; hooks=#{@methods.join(',')}")
  rescue StandardError, NotImplementedError => error
    disable(error)
  end
end

CradleAudioProfiler.install
