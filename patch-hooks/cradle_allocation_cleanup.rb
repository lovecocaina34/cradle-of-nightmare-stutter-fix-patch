# Allocation-only optimization. Preserve event order, deduplication, common
# events, selection logic, save layout, and disabled anti-lag settings.
module CradleAllocationCleanup
  ENABLE_PATH = File.expand_path('cradle-allocation-fix.txt', Dir.pwd)

  module MapEventsHook
    def update_events
      if Theo::AntiLag::Dispose_Sprite || Theo::AntiLag::Optimize_XY
        return super
      end
      # The original always duplicates last frame's cached event list, even
      # when the sole consumer (offscreen sprite disposal) is disabled.
      select_on_screen_events
      events = @cached_events.union(@keep_update_events, @forced_update_events)
      events.each { |event| event.update }
      @common_events.each { |event| event.update }
    end
  end

  def self.test_order
    # Test isolated mock events; no actual party, map, or event is touched.
    trace = []
    make_event = lambda do |name|
      event = Object.new
      event.define_singleton_method(:update) { trace << name }
      event
    end
    a, b, c, d, common = %w[a b c d common].map { |name| make_event.call(name) }
    probe = Object.new
    probe.instance_variable_set(:@cached_events, [a, a, b])
    probe.instance_variable_set(:@keep_update_events, [c, a])
    probe.instance_variable_set(:@forced_update_events, [d, b])
    probe.instance_variable_set(:@common_events, [common])
    probe.define_singleton_method(:select_on_screen_events) { trace << 'select' }
    probe.extend(MapEventsHook)
    expected = ([a, a, b] | [c, a] | [d, b])
    raise 'union semantics differ' unless [a, a, b].union([c, a], [d, b]) == expected
    result = probe.update_events
    raise 'event order/return mismatch' unless trace == %w[select a b c d common] && result == [common]
  end

  def self.install
    return unless File.file?(ENABLE_PATH)
    return unless defined?(Game_Map) && defined?(Theo::AntiLag)
    original = Game_Map.instance_method(:update_events)
    location = original.source_location
    # Restrict to the exact inspected script revision and configuration.
    unless original.owner == Game_Map && original.arity == 0 && location && location[1] == 334 &&
      Theo::AntiLag::Dispose_Sprite == false && Theo::AntiLag::Optimize_XY == false && [].respond_to?(:union)
      CradleDiagnostic.log("allocation cleanup: skipped (unexpected method/config: #{location.inspect})")
      return
    end
    test_order
    Game_Map.prepend(MapEventsHook)
    CradleDiagnostic.log('allocation cleanup: event update self-test passed; removed two unnecessary temporary arrays per map update')
  rescue StandardError, NotImplementedError => error
    CradleDiagnostic.log("allocation cleanup: skipped: #{error.class}: #{error.message}")
  end
end

CradleAllocationCleanup.install
