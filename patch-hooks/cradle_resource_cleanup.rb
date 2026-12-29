# Lifecycle-only fixes. Never evict a live shared Bitmap, change a map event,
# force a collection, or alter saved game state.
module CradleResourceCleanup
  MODE_PATH = File.expand_path('cradle-resource-cleanup.txt', Dir.pwd)
  FEATURES = %w[event_registry map_banner disposed_cache enemy_gauge].freeze
  @enabled = (File.read(MODE_PATH).split(/[\s,]+/) rescue []) & FEATURES
  @disabled = {}
  @counts = Hash.new(0)
  %w[event_sprite_entries banner_sprites banner_bitmaps cache_disposed_entries cache_prune_passes enemy_gauge_bitmaps].each { |key| @counts[key] = 0 }
  @installed = Hash.new(0)

  def self.log(message)
    CradleDiagnostic.log("resource cleanup: #{message}")
  rescue StandardError
  end

  def self.active?(feature)
    @enabled.include?(feature) && !@disabled[feature]
  end

  # This guard surrounds only our optional work, never the game's super call.
  def self.safe(feature)
    return unless active?(feature)
    yield
  rescue StandardError, NotImplementedError => error
    @disabled[feature] = true
    @counts["#{feature}_errors"] += 1
    log("disabled #{feature}: #{error.class}: #{error.message}")
    nil
  end

  def self.count(key, amount = 1)
    @counts[key] += amount
  end

  def self.metrics
    @counts.dup.merge('enabled' => @enabled.reject { |f| @disabled[f] }.join(','),
      'installed' => @installed.select { |feature, _| active?(feature) }.keys.join(','))
  end

  def self.dispose_owned_bitmap(bitmap, counter)
    return unless bitmap.is_a?(Bitmap) && !bitmap.disposed?
    bitmap.dispose
    count(counter)
  end

  def self.remove_disposed_registration(registry, id, sprite)
    return false unless sprite.disposed? && registry[id].equal?(sprite)
    registry.delete(id)
    true
  end

  def self.prune_disposed_entries(cache)
    before = cache.size
    cache.delete_if { |_key, value| value.is_a?(Bitmap) && value.disposed? }
    before - cache.size
  end

  def self.prune_cache
    safe('disposed_cache') do
      next unless defined?(Cache)
      cache = Cache.instance_variable_get(:@cache)
      next unless cache.is_a?(Hash)
      # Cache.include? already rejects disposed bitmaps. Leave every live
      # bitmap, every other object, and all other caches strictly alone.
      count('cache_disposed_entries', prune_disposed_entries(cache))
      count('cache_prune_passes')
    end
  end

  module EventRegistryHook
    def dispose(*args, &block)
      entry = CradleResourceCleanup.safe('event_registry') do
        char = @character
        temp = defined?($game_temp) ? $game_temp : nil
        if defined?(Game_Event) && char.is_a?(Game_Event) && temp && temp.respond_to?(:event_sprites)
          registry = temp.event_sprites
          [registry, char.id] if registry.is_a?(Hash)
        end
      end
      result = super(*args, &block)
      CradleResourceCleanup.safe('event_registry') do
        # An event ID may already refer to a new sprite for another map.
        # Identity check prevents removing that new, still-live sprite.
        if entry && CradleResourceCleanup.remove_disposed_registration(entry[0], entry[1], self)
          CradleResourceCleanup.count('event_sprite_entries')
        end
      end
      result
    end
  end

  module MapBannerHook
    def draw_background(*args, &block)
      old_sprite = @bg_sprite
      result = super(*args, &block)
      CradleResourceCleanup.safe('map_banner') do
        # The underlying draw_background assigns a shared Cache bitmap.
        # Remember that exact source so we can distinguish it from the
        # independently allocated overlay installed by refresh.
        if @bg_sprite && !@bg_sprite.equal?(old_sprite)
          @cradle_banner_source = [@bg_sprite, @bg_sprite.bitmap]
        end
      end
      result
    end

    def refresh(*args, &block)
      previous = @cradle_banner_owner
      @cradle_banner_source = nil
      result = super(*args, &block)
      CradleResourceCleanup.safe('map_banner') do
        source = @cradle_banner_source
        if source && @bg_sprite.equal?(source[0]) && !@bg_sprite.disposed?
          bitmap = @bg_sprite.bitmap
          # Only the known, newly created expanded banner bitmap is owned.
          # Never dispose the shared base bitmap, including on empty names.
          owned = bitmap if bitmap.is_a?(Bitmap) && !bitmap.equal?(source[1])
          @cradle_banner_owner = [@bg_sprite, owned]
          if previous && !previous[0].equal?(@bg_sprite)
            CradleResourceCleanup.release_banner(previous)
          end
        end
      end
      @cradle_banner_source = nil
      result
    end

    def dispose(*args, &block)
      owner = @cradle_banner_owner
      result = super(*args, &block)
      CradleResourceCleanup.safe('map_banner') do
        CradleResourceCleanup.release_banner(owner) if owner
        @cradle_banner_owner = nil
      end
      result
    end
  end

  def self.release_banner(pair)
    return unless pair
    sprite, bitmap = pair
    if sprite && !sprite.disposed?
      sprite.dispose
      count('banner_sprites')
    end
    dispose_owned_bitmap(bitmap, 'banner_bitmaps')
  end

  module EnemyGaugeHook
    def initialize(*args, &block)
      super(*args, &block)
      CradleResourceCleanup.safe('enemy_gauge') do
        # Sprite_Enemy_Gauge.initialize creates its own full-screen bitmap.
        # Capture precisely that allocation, not an arbitrary sprite bitmap.
        @cradle_owned_gauge_bitmap = bitmap if bitmap.is_a?(Bitmap)
      end
    end

    def dispose(*args, &block)
      owned = CradleResourceCleanup.safe('enemy_gauge') do
        @cradle_owned_gauge_bitmap if !disposed? && bitmap.equal?(@cradle_owned_gauge_bitmap)
      end
      result = super(*args, &block)
      CradleResourceCleanup.safe('enemy_gauge') do
        CradleResourceCleanup.dispose_owned_bitmap(owned, 'enemy_gauge_bitmaps') if disposed?
        @cradle_owned_gauge_bitmap = nil
      end
      result
    end
  end

  module MapCacheHook
    def setup(*args, &block)
      result = super(*args, &block)
      CradleResourceCleanup.prune_cache
      result
    end
  end

  module MapSpritesCacheHook
    def refresh_characters(*args, &block)
      result = super(*args, &block)
      CradleResourceCleanup.prune_cache
      result
    end

    def dispose(*args, &block)
      result = super(*args, &block)
      CradleResourceCleanup.prune_cache
      result
    end
  end

  module BattleCacheHook
    def dispose(*args, &block)
      result = super(*args, &block)
      CradleResourceCleanup.prune_cache
      result
    end
  end

  def self.install_hook(feature, owner, mod, *methods)
    return unless active?(feature)
    unless owner && methods.all? { |m| owner.method_defined?(m) || owner.private_method_defined?(m) }
      log("skipped #{feature}: #{owner || 'class missing'} #{methods.join(',')}")
      return
    end
    methods.each { |m| mod.send(:private, m) if owner.private_method_defined?(m) }
    unless owner.ancestors.include?(mod)
      owner.prepend(mod)
      @installed[feature] += 1
    end
    log("installed #{feature} on #{owner}")
  end

  # Each feature validates its ownership rules using isolated tiny native
  # resources before installing a hook on any real game object. If a test
  # fails, disable just that feature and leave the original behavior intact.
  def self.self_test
    safe('event_registry') do
      previous = Sprite.new
      replacement = Sprite.new
      registry = { 1 => previous, 2 => replacement }
      raise 'live registry removal' if remove_disposed_registration(registry, 1, previous)
      previous.dispose
      raise 'disposed registry entry not removed' unless remove_disposed_registration(registry, 1, previous)
      raise 'new registration was removed' if remove_disposed_registration(registry, 2, previous)
      raise 'new registration changed' unless registry[2].equal?(replacement) && !replacement.disposed?
      log('self-test event_registry passed')
    ensure
      previous.dispose if previous && !previous.disposed?
      replacement.dispose if replacement && !replacement.disposed?
    end
    safe('disposed_cache') do
      live = Bitmap.new(2, 2)
      dead = Bitmap.new(2, 2)
      dead.dispose
      cache = { live: live, dead: dead, other: :sentinel }
      raise 'disposed-cache self-test failed' unless prune_disposed_entries(cache) == 1 &&
        cache == { live: live, other: :sentinel } && !live.disposed?
      log('self-test disposed_cache passed')
    ensure
      live.dispose if live && !live.disposed?
      dead.dispose if dead && !dead.disposed?
    end
    safe('map_banner') do
      shared = Bitmap.new(2, 2)
      owned = Bitmap.new(3, 2)
      sprite = Sprite.new
      sprite.bitmap = owned
      # Do not use release_banner here: its counters are reserved for real
      # gameplay. Exercise the same native disposal order and ownership.
      sprite.dispose
      owned.dispose
      raise 'banner ownership self-test failed' unless sprite.disposed? && owned.disposed? && !shared.disposed?
      log('self-test map_banner passed')
    ensure
      sprite.dispose if sprite && !sprite.disposed?
      owned.dispose if owned && !owned.disposed?
      shared.dispose if shared && !shared.disposed?
    end
    safe('enemy_gauge') do
      gauge_sprite = Sprite.new
      gauge_bitmap = Bitmap.new(2, 2)
      gauge_sprite.bitmap = gauge_bitmap
      gauge_sprite.dispose
      gauge_bitmap.dispose unless gauge_bitmap.disposed?
      raise 'gauge ownership self-test failed' unless gauge_sprite.disposed? && gauge_bitmap.disposed?
      log('self-test enemy_gauge passed')
    ensure
      gauge_sprite.dispose if gauge_sprite && !gauge_sprite.disposed?
      gauge_bitmap.dispose if gauge_bitmap && !gauge_bitmap.disposed?
    end
  end

  def self.install
    log("requested #{@enabled.join(',')}")
    self_test
    safe('event_registry') { install_hook('event_registry', defined?(Sprite_Character) && Sprite_Character, EventRegistryHook, :dispose) }
    safe('map_banner') { install_hook('map_banner', defined?(Window_MapName) && Window_MapName, MapBannerHook, :refresh, :draw_background, :dispose) }
    safe('enemy_gauge') { install_hook('enemy_gauge', defined?(Sprite_Enemy_Gauge) && Sprite_Enemy_Gauge, EnemyGaugeHook, :initialize, :dispose) }
    safe('disposed_cache') do
      install_hook('disposed_cache', defined?(Game_Map) && Game_Map, MapCacheHook, :setup)
      install_hook('disposed_cache', defined?(Spriteset_Map) && Spriteset_Map, MapSpritesCacheHook, :refresh_characters, :dispose)
      install_hook('disposed_cache', defined?(Spriteset_Battle) && Spriteset_Battle, BattleCacheHook, :dispose)
    end
  end
end

CradleResourceCleanup.install
