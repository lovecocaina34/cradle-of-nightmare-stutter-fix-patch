# Opt-in, read-only diagnostics. No forced GC, cache eviction, gameplay
# changes or per-frame file writes. Records frame intervals, resource state
# and low-frequency heap censuses in a separate, per-launch text file.
module CradleProfiler
  ENABLE_PATH = File.expand_path('cradle-profile-enabled.txt', Dir.pwd)
  LIGHT_PATH = File.expand_path('cradle-profile-lite.txt', Dir.pwd)
  EXCEPTIONS_PATH = File.expand_path('cradle-profile-exceptions.txt', Dir.pwd)
  NATIVE_MEMORY_PATH = File.expand_path('cradle-profile-native-memory.txt', Dir.pwd)
  INTERVAL = 10.0
  CENSUS_INTERVAL = 60.0
  MAX_FRAMES = 1200
  MIB = 1024.0 * 1024.0
  @full = File.file?(ENABLE_PATH)
  @lite = !@full && File.file?(LIGHT_PATH)
  @enabled = @full || @lite
  @frames = []
  @raw_frames = []
  @graphics_ms = []
  @exceptions = Hash.new(0)
  @exception_other = 0
  @frame_resets = 0
  @max_probe_ms = 0.0
  @prev_probe_ms = 0.0
  @census_interval = CENSUS_INTERVAL

  def self.clock
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def self.enabled?
    @enabled
  end

  def self.log_line(kind, fields = {})
    return unless @path
    prefix = "#{Time.now.strftime('%Y-%m-%dT%H:%M:%S%z')}\t#{kind}"
    values = fields.map do |key, value|
      value = format('%.3f', value) if value.is_a?(Float)
      value = value.to_s.gsub(/[\t\r\n]/, ' ')
      "#{key}=#{value}"
    end
    File.open(@path, 'a') { |file| file.puts(([prefix] + values).join("\t")) }
  end

  def self.diagnostic(message)
    CradleDiagnostic.log("profiler: #{message}")
  rescue StandardError
  end

  # Optional read-only Windows process counters. Fail closed if Fiddle or
  # the correct native ABI isn't available. No handles are opened to other
  # processes, and no external application is started.
  module WindowsMemory
    def self.install
      return false unless RUBY_PLATFORM =~ /mingw|mswin/i
      require 'fiddle'
      # The bundled static Fiddle extension may omit its Ruby-side thread
      # error accessors. Define only missing accessors, just as the mute hook
      # does, before calling the read-only current-process memory API.
      { win32_last_error: :__FIDDLE_WIN32_LAST_ERROR__,
        win32_last_socket_error: :__FIDDLE_WIN32_LAST_SOCKET_ERROR__,
        last_error: :__FIDDLE_LAST_ERROR__ }.each do |name, storage|
        writer = "#{name}=".to_sym
        Fiddle.define_singleton_method(name) { Thread.current[storage] } unless Fiddle.respond_to?(name)
        Fiddle.define_singleton_method(writer) { |value| Thread.current[storage] = value } unless Fiddle.respond_to?(writer)
      end
      abi = if Fiddle::SIZEOF_VOIDP == 4
        return false unless Fiddle::Function.const_defined?(:STDCALL)
        Fiddle::Function::STDCALL
      else
        Fiddle::Function::DEFAULT
      end
      @kernel = Fiddle::Handle.new('kernel32.dll')
      @psapi = Fiddle::Handle.new('psapi.dll')
      current_process = Fiddle::Function.new(@kernel['GetCurrentProcess'], [], Fiddle::TYPE_VOIDP, abi)
      @process = current_process.call
      @query = Fiddle::Function.new(@psapi['GetProcessMemoryInfo'],
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_INT, abi)
      @size = 8 + 9 * Fiddle::SIZEOF_VOIDP
      @buffer = Fiddle::Pointer.malloc(@size, Fiddle::RUBY_FREE)
      @format = Fiddle::SIZEOF_VOIDP == 4 ? 'L<*' : 'Q<*'
      true
    rescue LoadError, StandardError => error
      CradleProfiler.diagnostic("native memory counters unavailable: #{error.class}: #{error.message}")
      false
    end

    def self.read
      return {} unless @query && @buffer
      @buffer[0, @size] = [@size, 0].pack('L<2') + "\0" * (@size - 8)
      return {} if @query.call(@process, @buffer, @size) == 0
      data = @buffer[0, @size]
      faults = data[0, 8].unpack('L<2')[1]
      values = data[8, @size - 8].unpack(@format)
      { private_mib: values[8] / MIB, working_set_mib: values[1] / MIB,
        peak_working_set_mib: values[0] / MIB, page_faults: faults }
    rescue StandardError => error
      CradleProfiler.diagnostic("native memory counter failed: #{error.class}: #{error.message}")
      @query = nil
      {}
    end
  end

  def self.read_start
    return unless @enabled
    clock
  rescue StandardError, NotImplementedError => error
    disable(error)
    nil
  end

  def self.disable(error)
    @enabled = false
    begin
      @trace.disable if @trace && @trace.enabled?
    rescue StandardError, NotImplementedError
    end
    diagnostic("disabled after #{error.class}: #{error.message}")
    begin
      log_line('ERROR', error_class: error.class, message: error.message)
    rescue StandardError
    end
  end

  def self.scene_context
    scene = defined?(SceneManager) && SceneManager.respond_to?(:scene) ? SceneManager.scene : nil
    map = defined?($game_map) ? $game_map : nil
    [scene ? scene.class : nil, map ? map.map_id : nil]
  end

  def self.percentile(sorted, pct)
    return 0.0 if sorted.empty?
    sorted[[(sorted.length * pct).ceil - 1, 0].max]
  end

  def self.flush_frames(now, reason)
    return if @frames.empty?
    sorted = @frames.sort
    sum_ms = @frames.sum
    context = @context || []
    log_line('FRAME', elapsed_s: now - @started, reason: reason,
      scene: context[0], map: context[1], frames: sorted.length,
      fps: sum_ms > 0 ? 1000.0 * sorted.length / sum_ms : 0,
      p50_ms: percentile(sorted, 0.50), p95_ms: percentile(sorted, 0.95),
      p99_ms: percentile(sorted, 0.99), max_ms: sorted[-1], raw_max_ms: @raw_frames.max,
      gt_20ms: sorted.count { |v| v > 20 }, gt_25ms: sorted.count { |v| v > 25 },
      gt_33ms: sorted.count { |v| v > 33.333 }, gt_50ms: sorted.count { |v| v > 50 },
      gt_100ms: sorted.count { |v| v > 100 },
      graphics_update_avg_ms: @graphics_ms.empty? ? 0.0 : @graphics_ms.sum / @graphics_ms.length,
      frame_resets: @frame_resets, max_previous_probe_ms: @max_probe_ms)
    @frames.clear
    @raw_frames.clear
    @graphics_ms.clear
    @frame_resets = 0
    @max_probe_ms = 0.0
    @segment_started = now
  end

  def self.ivar(object, name)
    object && object.instance_variable_get(name)
  end

  def self.size_of(object)
    object.respond_to?(:size) ? object.size : 0
  end

  def self.disposed?(object)
    object && object.respond_to?(:disposed?) && object.disposed?
  end

  def self.bitmap_bytes(bitmap)
    return 0 unless bitmap.is_a?(Bitmap) && !bitmap.disposed?
    bitmap.width * bitmap.height * 4
  rescue StandardError
    0
  end

  def self.cache_snapshot
    cache = defined?(Cache) ? Cache.instance_variable_get(:@cache) : nil
    return {} unless cache.is_a?(Hash)
    result = { cache_entries: cache.size, cache_live_entries: 0, cache_disposed_entries: 0,
      cache_other_entries: 0, cache_unique_live_bitmaps: 0 }
    seen = {}
    bytes = Hash.new(0)
    cache.each do |key, value|
      unless value.is_a?(Bitmap)
        result[:cache_other_entries] += 1
        next
      end
      if value.disposed?
        result[:cache_disposed_entries] += 1
        next
      end
      result[:cache_live_entries] += 1
      next if seen[value.object_id]
      seen[value.object_id] = true
      path = key.is_a?(Array) ? key[0] : key
      kind = if path.is_a?(String) && path.valid_encoding? && path =~ %r{\AGraphics/([^/]+)/}i
        Regexp.last_match(1).downcase.gsub(/[^a-z0-9_]/, '_')
      else
        'other'
      end
      bytes[kind] += bitmap_bytes(value)
    end
    result[:cache_unique_live_bitmaps] = seen.size
    result[:cache_est_rgba_mib] = bytes.values.sum / MIB
    bytes.each { |kind, total| result["cache_#{kind}_mib"] = total / MIB }
    result
  end

  def self.animation_snapshot(result, owner, prefix)
    return unless owner && owner.class_variable_defined?(:@@_reference_count)
    table = owner.class_variable_get(:@@_reference_count)
    return unless table.is_a?(Hash)
    result["#{prefix}_refs"] = table.size
    result["#{prefix}_disposed_zero_refs"] = table.count { |bitmap, count| count == 0 && disposed?(bitmap) }
  end

  def self.map_snapshot
    map = defined?($game_map) ? $game_map : nil
    temp = defined?($game_temp) ? $game_temp : nil
    scene = defined?(SceneManager) ? SceneManager.scene : nil
    spriteset = ivar(scene, :@spriteset)
    data = ivar(map, :@map)
    events = ivar(map, :@events)
    common = ivar(map, :@common_events)
    registered = ivar(temp, :@event_sprites)
    result = {
      scene: scene ? scene.class : nil, map: map ? map.map_id : nil,
      map_width: data && data.respond_to?(:width) ? data.width : nil,
      map_height: data && data.respond_to?(:height) ? data.height : nil,
      map_events: size_of(events), map_cached_events: size_of(ivar(map, :@cached_events)),
      map_common_events: size_of(common), map_active_common_events: common.is_a?(Array) ? common.count { |event| ivar(event, :@interpreter) } : 0,
      map_light_sources: size_of(ivar(map, :@light_sources)), map_shadow_surfaces: size_of(ivar(map, :@surfaces)),
      map_registered_sprites: size_of(registered),
      map_registered_disposed_sprites: registered.is_a?(Hash) ? registered.values.count { |sprite| disposed?(sprite) } : 0,
      map_registered_stale_sprites: registered.is_a?(Hash) && events.is_a?(Hash) ? registered.count { |id, sprite| !events[id].equal?(ivar(sprite, :@character)) } : 0,
      spriteset_characters: size_of(ivar(spriteset, :@character_sprites)),
      spriteset_particles: size_of(ivar(spriteset, :@particles)),
      spriteset_enemies: size_of(ivar(spriteset, :@enemy_sprites)),
      active_item_popups: size_of(ivar(temp, :@streffect)),
      scene_stack: defined?(SceneManager) ? size_of(SceneManager.instance_variable_get(:@stack)) : 0,
      weather_type: ivar(ivar(spriteset, :@weather), :@type),
      weather_power: ivar(ivar(spriteset, :@weather), :@power),
      weather_sprites: size_of(ivar(ivar(spriteset, :@weather), :@sprites))
    }
    # Inspect light-owner references without touching live light textures.
    light_sources = ivar(map, :@light_sources)
    seen_light = {}
    light_bytes = 0
    if light_sources.is_a?(Array)
      light_sources.each do |event|
        bitmap = ivar(ivar(event, :@light), :@bitmap)
        next unless bitmap.is_a?(Bitmap) && !seen_light[bitmap.object_id]
        seen_light[bitmap.object_id] = true
        light_bytes += bitmap_bytes(bitmap)
      end
    end
    result[:map_light_bitmap_mib] = light_bytes / MIB
    stale_light_bytes = 0
    if registered.is_a?(Hash) && events.is_a?(Hash)
      registered.each do |id, sprite|
        char = ivar(sprite, :@character)
        next if events[id].equal?(char)
        bitmap = ivar(ivar(char, :@light), :@bitmap)
        next unless bitmap.is_a?(Bitmap) && !seen_light[bitmap.object_id]
        seen_light[bitmap.object_id] = true
        stale_light_bytes += bitmap_bytes(bitmap)
      end
    end
    result[:registry_stale_light_bitmap_mib] = stale_light_bytes / MIB
    animation_snapshot(result, defined?(Sprite_Base) ? Sprite_Base : nil, 'base_animation')
    animation_snapshot(result, defined?(Sprite_Picture) ? Sprite_Picture : nil, 'picture_animation')
    result
  end

  def self.gc_snapshot(now)
    stat = GC.stat
    fields = {}
    [:count, :minor_gc_count, :major_gc_count, :heap_live_slots, :heap_free_slots,
     :heap_allocated_pages, :old_objects, :total_allocated_objects, :total_freed_objects,
     :malloc_increase_bytes, :oldmalloc_increase_bytes].each do |key|
      fields["gc_#{key}"] = stat[key] if stat.key?(key)
    end
    if @last_gc
      [:count, :minor_gc_count, :major_gc_count, :total_allocated_objects, :total_freed_objects].each do |key|
        fields["gc_delta_#{key}"] = stat[key] - @last_gc[key] if stat[key] && @last_gc[key]
      end
    end
    @last_gc = stat
    begin
      if GC.respond_to?(:total_time)
        total_time = GC.total_time
        fields[:gc_total_ms] = total_time / 1_000_000.0
        fields[:gc_delta_ms] = (total_time - @last_gc_time) / 1_000_000.0 if @last_gc_time
        @last_gc_time = total_time
      end
      fields[:gc_measuring_time] = GC.measure_total_time if GC.respond_to?(:measure_total_time)
    rescue StandardError, NotImplementedError
      fields[:gc_timing_unavailable] = true
    end
    begin
      times = Process.times
      cpu = times.utime + times.stime
      fields[:cpu_core_pct] = (cpu - @last_cpu) * 100.0 / (now - @last_cpu_at) if @last_cpu && now > @last_cpu_at
      @last_cpu, @last_cpu_at = cpu, now
    rescue StandardError, NotImplementedError
      fields[:cpu_unavailable] = true
    end
    fields
  end

  # Expensive ObjectSpace enumeration is deliberately less frequent than
  # frame sampling. Counts describe Ruby-visible wrappers (including any
  # unreachable objects not yet collected), NOT proof of native leaks.
  def self.census(now)
    began = clock
    result = {}
    if defined?(Bitmap)
      live = disposed = bytes = 0
      ObjectSpace.each_object(Bitmap) do |bitmap|
        if bitmap.disposed?
          disposed += 1
        else
          live += 1
          bytes += bitmap_bytes(bitmap)
        end
      end
      result.merge!(bitmap_live: live, bitmap_disposed: disposed, bitmap_est_rgba_mib: bytes / MIB)
    end
    if defined?(Sprite)
      live = disposed = characters = stale_characters = gauge_sprites = 0
      map_id = defined?($game_map) && $game_map ? $game_map.map_id : nil
      ObjectSpace.each_object(Sprite) do |sprite|
        if sprite.disposed?
          disposed += 1
        else
          live += 1
        end
        if defined?(Sprite_Character) && sprite.is_a?(Sprite_Character)
          characters += 1
          char = ivar(sprite, :@character)
          old_map_id = ivar(char, :@map_id)
          stale_characters += 1 if old_map_id && map_id && old_map_id != map_id
        end
        gauge_sprites += 1 if defined?(Sprite_Enemy_Gauge) && sprite.is_a?(Sprite_Enemy_Gauge)
      end
      result.merge!(sprite_live: live, sprite_disposed: disposed, character_wrappers: characters,
        character_wrappers_other_maps: stale_characters, enemy_gauge_wrappers: gauge_sprites)
    end
    [[defined?(Viewport) ? Viewport : nil, 'viewport'],
     [defined?(Game_Event) ? Game_Event : nil, 'event'],
     [defined?(Light_SSource) ? Light_SSource : nil, 'light']].each do |klass, prefix|
      next unless klass
      result["#{prefix}_wrappers"] = ObjectSpace.each_object(klass).count
    end
    result[:elapsed_s] = now - @started
    result[:enumeration_ms] = (clock - began) * 1000.0
    log_line('CENSUS', result)
    result[:enumeration_ms]
  rescue StandardError, NotImplementedError => error
    diagnostic("census skipped: #{error.class}: #{error.message}")
    log_line('CENSUS_ERROR', error_class: error.class, message: error.message)
  end

  def self.errors_snapshot
    sizes = {}
    ['errors.txt', 'mkxp-test.log'].each do |name|
      path = File.expand_path(name, Dir.pwd)
      size = File.file?(path) ? File.size(path) : 0
      sizes[name == 'errors.txt' ? :errors_bytes : :diagnostic_bytes] = size
      # Preserve recent game error reports even if the original game resets
      # errors.txt at the next startup. Never write to the game's error file.
      if name == 'errors.txt' && size > (@last_errors_size || 0)
        File.open(path, 'rb') do |file|
          offset = [@last_errors_size || 0, size - 2048].max
          file.seek(offset)
          excerpt = file.read(2048).to_s.force_encoding('UTF-8').scrub
          log_line('GAME_ERROR', bytes: size, excerpt: excerpt)
        end
      end
      @last_errors_size = size if name == 'errors.txt'
    end
    sizes
  end

  def self.resource_snapshot(now)
    fields = { elapsed_s: now - @started }
    fields.merge!(map_snapshot)
    fields.merge!(cache_snapshot)
    fields.merge!(gc_snapshot(now))
    fields.merge!(WindowsMemory.read) if @native_memory
    fields.merge!(errors_snapshot)
    fields.merge!(CradleEventFastpath.metrics) if defined?(CradleEventFastpath)
    if defined?(CradleResourceCleanup)
      CradleResourceCleanup.metrics.each { |key, value| fields["cleanup_#{key}"] = value }
    end
    log_line('RESOURCE', fields)
    CradleAudioProfiler.flush if defined?(CradleAudioProfiler) && CradleAudioProfiler.enabled?
    if defined?(CradleHeapStudy) && CradleHeapStudy.enabled?
      CradleHeapStudy.record(now - @started, fields[:scene], fields[:map])
    end
    unless @exceptions.empty? && @exception_other == 0
      @exceptions.each { |signature, count| log_line('RUBY_RAISE', signature: signature, count: count) }
      log_line('RUBY_RAISE', signature: 'other', count: @exception_other) if @exception_other > 0
      @exceptions.clear
      @exception_other = 0
    end
  end

  def self.record(started, finished)
    return unless @enabled && started
    began = clock
    context = scene_context
    if @previous_tick
      raw = (started - @previous_tick) * 1000.0
      @raw_frames << raw
      # The immediately previous diagnostic pass was part of the measured
      # interval. Report raw_max separately and subtract only measured probe
      # wall time for p50/p95/p99 so our own logging isn't mistaken for lag.
      @frames << [raw - @prev_probe_ms, 0.0].max
      @max_probe_ms = [@max_probe_ms, @prev_probe_ms].max
    end
    if @context && context != @context
      flush_frames(started, 'scene_or_map_change')
    end
    @context = context
    @segment_started ||= started
    @graphics_ms << (finished - started) * 1000.0
    if started - @segment_started >= INTERVAL || @frames.length >= MAX_FRAMES
      flush_frames(started, 'interval')
    end
    if !@last_resource || started - @last_resource >= (@lite ? 30.0 : INTERVAL)
      resource_snapshot(started)
      @last_resource = started
      # The earlier multi-pass wrapper census was visibly expensive on a
      # large heap. Once backed off, schedule it in a menu rather than
      # creating periodic hitching during active map or battle gameplay.
      census_due = !@last_census || started - @last_census >= @census_interval
      gameplay = %w[Scene_Map Scene_Battle].include?(context[0].to_s)
      if !@lite && census_due && (@census_interval <= CENSUS_INTERVAL || !gameplay)
        cost = census(started)
        @last_census = started
        if cost.is_a?(Numeric) && cost > 12.0 && @census_interval < 300.0
          @census_interval = [@census_interval * 2, 300.0].min
          log_line('CENSUS_BACKOFF', elapsed_s: started - @started, new_interval_s: @census_interval,
            reason: 'diagnostic enumeration exceeded 12ms')
        end
      end
    end
    @previous_tick = started
    @prev_probe_ms = (clock - began) * 1000.0
    # Every diagnostic pass with nontrivial overhead is declared explicitly.
    log_line('PROBE_COST', elapsed_s: started - @started, ms: @prev_probe_ms) if @prev_probe_ms >= 4.0
  rescue StandardError, NotImplementedError => error
    disable(error)
  end

  module GraphicsHook
    def update(*args, &block)
      start = CradleProfiler.read_start
      result = super(*args, &block)
      CradleProfiler.record(start, CradleProfiler.read_start) if start && CradleProfiler.enabled?
      result
    end

    def frame_reset(*args, &block)
      result = super(*args, &block)
      CradleProfiler.note_frame_reset
      result
    end
  end

  def self.note_frame_reset
    @frame_resets += 1 if @enabled
  end

  def self.install
    return unless @enabled
    @started = clock
    dir = File.expand_path('diagnostics', Dir.pwd)
    dir = Dir.pwd unless File.directory?(dir)
    @path = File.join(dir, "cradle-profile-#{Time.now.strftime('%Y%m%d-%H%M%S')}-#{Process.pid}.log")
    # Native calls are separately opt-in. The frame, cache, Ruby heap and
    # cleanup instrumentation works without them or any native sidecar.
    @native_memory = File.file?(NATIVE_MEMORY_PATH) && WindowsMemory.install
    @last_census = @started - CENSUS_INTERVAL + INTERVAL
    log_line('START', version: 2, mode: @lite ? 'light' : 'full', pid: Process.pid, ruby: RUBY_VERSION, platform: RUBY_PLATFORM,
      frame_interval_s: INTERVAL, resource_interval_s: (@lite ? 30.0 : INTERVAL),
      census_interval_s: (@lite ? 0.0 : CENSUS_INTERVAL), native_memory: @native_memory,
      exception_trace: File.file?(EXCEPTIONS_PATH),
      note: 'frame intervals are Graphics.update call intervals, not GPU presentation timestamps; bitmap MiB are RGBA estimates')
    # Optional exception tracing is disabled by default; a separate marker
    # allows a targeted follow-up run. Aggregate bounded signatures only.
    if File.file?(EXCEPTIONS_PATH)
      @trace = TracePoint.new(:raise) do |tp|
        signature = "#{tp.raised_exception.class}:#{File.basename(tp.path.to_s)}:#{tp.lineno}"
        if @exceptions.key?(signature) || @exceptions.size < 24
          @exceptions[signature] += 1
        else
          @exception_other += 1
        end
      end
      @trace.enable
    end
    Graphics.singleton_class.prepend(GraphicsHook)
    diagnostic("enabled: #{@path}")
    at_exit do
      @trace.disable if @trace && @trace.enabled?
      if @enabled
        begin
          now = clock
          flush_frames(now, 'exit')
          errors_snapshot
          CradleAudioProfiler.flush('exit') if defined?(CradleAudioProfiler) && CradleAudioProfiler.enabled?
          if defined?(CradleHeapStudy) && CradleHeapStudy.enabled?
            CradleHeapStudy.on_exit(now - @started, @context && @context[0], @context && @context[1])
          end
          reason = $!
          log_line('END', elapsed_s: now - @started,
            exit_status: (reason.status if reason.is_a?(SystemExit)),
            error: (reason.class if reason && !reason.is_a?(SystemExit)))
        rescue StandardError, NotImplementedError => error
          diagnostic("exit log failed: #{error.class}: #{error.message}")
        end
      end
    end
  rescue LoadError, StandardError, NotImplementedError => error
    disable(error)
  end
end

CradleProfiler.install
