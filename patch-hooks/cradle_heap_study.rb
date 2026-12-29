# Read-only heap diagnostics. Summarize types and direct container sizes;
# never collect object contents, change game state, or force a collection.
module CradleHeapStudy
  ENABLE_PATH = File.expand_path('cradle-heap-study.txt', Dir.pwd)
  @enabled = File.file?(ENABLE_PATH) && File.file?(File.expand_path('cradle-profile-enabled.txt', Dir.pwd))
  @class_interval = 1200.0
  @type_interval = 60.0
  @class_samples = 0
  @seen_map = false
  @menus = %w[Scene_Menu Scene_Status Scene_Equip Scene_Item Scene_System Scene_Save Scene_Skill]
  @sample_frame = 0
  @sampling = false
  @scope_stats = {}

  def self.enabled?
    @enabled
  end

  # Optional native Ruby introspection is useful if included in this mkxp
  # build, but the basic ObjectSpace counters work even without objspace.so.
  def self.install
    return unless @enabled
    begin
      require 'objspace'
    rescue LoadError, StandardError, NotImplementedError
    end
    install_allocation_scopes
    CradleDiagnostic.log("heap study: installed; type counters=#{ObjectSpace.respond_to?(:count_objects)}, extended counters=#{ObjectSpace.respond_to?(:count_imemo_objects)}")
  rescue StandardError, NotImplementedError => error
    @enabled = false
    CradleDiagnostic.log("heap study: skipped: #{error.class}: #{error.message}")
  end

  # Sample one map update in 120. GC.stat(:total_allocated_objects) is a
  # monotonic counter; subtracting it around a method measures allocations
  # made during that method, including callees. No allocation tracing or
  # GC changes are needed. Nested scope counts must not be added together.
  def self.begin_scene
    return false unless @enabled && !@sampling
    @sample_frame += 1
    return false unless @sample_frame % 120 == 0
    @scope_map = defined?($game_map) && $game_map ? $game_map.map_id : nil
    @sampling = true
  rescue StandardError, NotImplementedError
    @sampling = false
    false
  end

  def self.end_scene
    @sampling = false
  end

  def self.sampling?
    @enabled && @sampling
  end

  def self.scope_start
    GC.stat(:total_allocated_objects)
  rescue StandardError, NotImplementedError
    nil
  end

  def self.scope_finish(label, started)
    return unless started
    amount = GC.stat(:total_allocated_objects) - started
    stat = (@scope_stats[[@scope_map, label]] ||= [0, 0, 0])
    stat[0] += 1
    stat[1] += amount
    stat[2] = amount if amount > stat[2]
  rescue StandardError, NotImplementedError
  end

  module SceneScope
    def update
      sampled = CradleHeapStudy.begin_scene
      return super unless sampled
      begin
        before = CradleHeapStudy.scope_start
        result = super
        CradleHeapStudy.scope_finish('scene_map_update', before)
        result
      ensure
        CradleHeapStudy.end_scene
      end
    end
  end

  # Generate only fixed, inspected method names with their original
  # signatures; the unsampled path is a simple conditional plus super,
  # and does not allocate a rest-argument or block array on every call.
  def self.install_scope(owner, methods)
    return unless owner
    hook = Module.new
    methods.each do |name, label, optional|
      next unless owner.method_defined?(name) || owner.private_method_defined?(name)
      arity = owner.instance_method(name).arity
      next unless arity == (optional ? -1 : 0)
      signature = optional ? '(main = false)' : ''
      hook.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
        def #{name}#{signature}
          return super unless CradleHeapStudy.sampling?
          before = CradleHeapStudy.scope_start
          result = super
          CradleHeapStudy.scope_finish(#{label.inspect}, before)
          result
        end
      RUBY
      hook.send(:private, name) if owner.private_method_defined?(name)
    end
    owner.prepend(hook)
  end

  def self.install_allocation_scopes
    return unless defined?(Scene_Map) && Scene_Map.instance_method(:update).arity == 0
    install_scope(defined?(Game_Map) && Game_Map, [
      [:update, 'map_logic', true], [:update_events, 'event_logic', false],
      [:update_interpreter, 'event_interpreter', false]])
    install_scope(defined?(Spriteset_Map) && Spriteset_Map, [
      [:update, 'map_render_logic', false], [:update_characters, 'character_sprites', false],
      [:update_weather, 'weather', false], [:update_lights, 'lighting', false],
      [:update_pictures, 'pictures', false], [:update_viewports, 'viewports', false]])
    install_scope(defined?(Spriteset_Weather) && Spriteset_Weather, [[:update, 'weather_particles', false]])
    Scene_Map.prepend(SceneScope)
  rescue StandardError, NotImplementedError => error
    CradleDiagnostic.log("heap study: allocation scope sampling incomplete: #{error.class}: #{error.message}")
  end

  def self.flush_scopes(elapsed)
    grouped = {}
    @scope_stats.each do |(map, label), (count, total, max)|
      fields = (grouped[map] ||= { elapsed_s: elapsed, map: map })
      fields["#{label}_samples"] = count
      fields["#{label}_avg_allocations"] = total.to_f / count
      fields["#{label}_max_allocations"] = max
    end
    grouped.each_value { |fields| CradleProfiler.log_line('ALLOC_SCOPES', fields) }
    @scope_stats.clear
  end

  def self.type_counts(elapsed, scene, map)
    start = CradleProfiler.clock
    stat = GC.stat
    fields = { elapsed_s: elapsed, scene: scene, map: map, gc_count: stat[:count],
      gc_major_count: stat[:major_gc_count], gc_old_objects: stat[:old_objects],
      gc_heap_live_slots: stat[:heap_live_slots] }
    ObjectSpace.count_objects.each { |type, count| fields["ruby_#{type}"] = count }
    if ObjectSpace.respond_to?(:count_imemo_objects)
      begin
        ObjectSpace.count_imemo_objects.each { |type, count| fields["imemo_#{type}"] = count }
      rescue StandardError, NotImplementedError
      end
    end
    if ObjectSpace.respond_to?(:count_tdata_objects)
      begin
        ObjectSpace.count_tdata_objects.sort_by { |_klass, count| -count }.first(20).each do |klass, count|
          name = klass.is_a?(Module) ? klass.name : klass.to_s
          fields["data_#{name.to_s.gsub(/[^a-zA-Z0-9_:]/, '_')}"] = count
        end
      rescue StandardError, NotImplementedError
      end
    end
    fields[:scan_ms] = (CradleProfiler.clock - start) * 1000.0
    CradleProfiler.log_line('HEAP_TYPES', fields)
  end

  def self.root_counts(elapsed, scene, map)
    fields = { elapsed_s: elapsed, scene: scene, map: map }
    roots = {
      game_map: (defined?($game_map) && $game_map),
      game_temp: (defined?($game_temp) && $game_temp),
      game_system: (defined?($game_system) && $game_system),
      game_party: (defined?($game_party) && $game_party),
      game_troop: (defined?($game_troop) && $game_troop),
      game_actors: (defined?($game_actors) && $game_actors),
      game_self_switches: (defined?($game_self_switches) && $game_self_switches),
      game_variables: (defined?($game_variables) && $game_variables),
      game_switches: (defined?($game_switches) && $game_switches),
      a1_common: (defined?($a1_common) && $a1_common),
      cache: (defined?(Cache) && Cache),
      scene_manager: (defined?(SceneManager) && SceneManager),
      battle_manager: (defined?(BattleManager) && BattleManager)
    }
    roots.each do |name, root|
      next unless root
      root.instance_variables.each do |ivar|
        value = root.instance_variable_get(ivar)
        next unless value.is_a?(Array) || value.is_a?(Hash)
        fields["#{name}_#{ivar.to_s.delete_prefix('@')}"] = value.size
      end
    end
    # MapTable's current dense array grid is part of the saved Game_Map.
    # Inspect it, but do not convert its representation or allocate cells.
    game_map = roots[:game_map]
    table = game_map && game_map.instance_variable_get(:@table)
    rows = table && table.instance_variable_get(:@table)
    if rows.is_a?(Array)
      cells = nonempty = refs = stale = 0
      events = game_map.instance_variable_get(:@events)
      rows.each do |row|
        next unless row.is_a?(Array)
        row.each do |cell|
          next unless cell.is_a?(Array)
          cells += 1
          next if cell.empty?
          nonempty += 1
          refs += cell.size
          if events.is_a?(Hash)
            stale += cell.count { |event| !events[event.instance_variable_get(:@id)].equal?(event) }
          end
        end
      end
      fields.merge!(map_table_cells: cells, map_table_nonempty_cells: nonempty,
        map_table_event_refs: refs, map_table_stale_refs: stale)
    end
    CradleProfiler.log_line('ROOT_CONTAINERS', fields)
  end

  # Exact counts of Ruby-visible objects by class. Run only in menus and on
  # exit, not during movement or battle; don't retain any enumerated object.
  def self.class_counts(elapsed, scene, map, reason)
    start = CradleProfiler.clock
    counts = Hash.new(0)
    total = 0
    ObjectSpace.each_object do |object|
      begin
        counts[object.class] += 1
        total += 1
      rescue NoMethodError
        # BasicObject subclasses without #class are not required for the
        # diagnostic. Built-in type counters cover those cells separately.
      end
    end
    names = Hash.new(0)
    counts.each { |klass, count| names[klass.name || '(anonymous)'] += count }
    top = names.sort_by { |_name, count| -count }.first(40)
    selected = names.select do |name, _count|
      name =~ /\A(?:Game_|Scene_|Sprite|Spriteset|Window|RPG::Map|RPG::Event|RPG::Move|MapTable|Fiber\z|Proc\z|Binding\z|Bitmap\z|Table\z|Rect\z|Color\z|Tone\z|Viewport\z|Light)/
    end
    fields = { elapsed_s: elapsed, scene: scene, map: map, reason: reason,
      objects_counted: total, classes_counted: names.size,
      scan_ms: (CradleProfiler.clock - start) * 1000.0 }
    (top.to_h.merge(selected)).each { |name, count| fields["class_#{name.gsub(/[^a-zA-Z0-9_:]/, '_')}"] = count }
    CradleProfiler.log_line('HEAP_CLASSES', fields)
    @class_samples += 1
    @last_class_time = elapsed
  end

  def self.record(elapsed, scene, map)
    return unless @enabled
    @seen_map = true if scene.to_s == 'Scene_Map'
    if !@last_type_time || elapsed - @last_type_time >= @type_interval
      type_counts(elapsed, scene, map)
      root_counts(elapsed, scene, map)
      flush_scopes(elapsed)
      @last_type_time = elapsed
    end
    if @seen_map && @menus.include?(scene.to_s) && @class_samples < 6 &&
      elapsed >= 60 && (!@last_class_time || elapsed - @last_class_time >= @class_interval)
      class_counts(elapsed, scene, map, 'menu')
    end
  rescue StandardError, NotImplementedError => error
    @enabled = false
    CradleDiagnostic.log("heap study: disabled: #{error.class}: #{error.message}")
    CradleProfiler.log_line('HEAP_ERROR', error_class: error.class, message: error.message)
  end

  def self.on_exit(elapsed, scene, map)
    return unless @enabled
    type_counts(elapsed, scene, map)
    flush_scopes(elapsed)
    class_counts(elapsed, scene, map, 'exit') if @seen_map
  rescue StandardError, NotImplementedError => error
    CradleDiagnostic.log("heap study: exit census skipped: #{error.class}: #{error.message}")
  end
end

CradleHeapStudy.install
