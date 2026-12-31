# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
# Data-only local outfit mods. Never loads or evaluates user-supplied Ruby.
module CradleMods
  ID_RANGE = (10000..10999)
  ACTOR_ID = 1
  COMPANION_ID = 7
  COMPANION_FACE = "\u8f89\u56e2"
  MOD_ICON_BASE = 30000
  NAMESPACE = '__cradle_mods'
  PLAYER_GRAPHIC = "乐晴"
  PLAYER_FACE = "乐晴 头像3"
  # Verified player-only sprite routes. Preserve the original event's direction,
  # pattern, delays and position; only swap the rendered character sheet.
  ACTION_MAP = {
    '乐晴' => { 0 => 'walk', 1 => 'walk', 4 => 'injury', 5 => 'idle_front', 6 => 'rest_rise' },
    '乐晴-花篮休息用' => { 1 => 'rest_rise', 2 => 'rest_sit', 3 => 'rest_sit', 4 => 'rest_back',
      5 => 'rest_effect', 6 => 'rest_sit', 7 => 'rest_rise' },
    '乐晴-坠落' => { 0 => 'fall_down', 1 => 'fall_left', 2 => 'fall_right', 3 => 'fall_up' },
    '乐晴-死尸' => { 0 => 'death', 4 => 'death_dark' },
    '乐晴3' => { 0 => 'walk', 3 => 'rest_sit' },
    '乐晴5' => { 3 => 'rest_sit' },
    '乐晴-换装' => { 1 => 'walk', 4 => 'rest_front' },
    '乐晴-换装2' => { 1 => 'walk', 2 => 'walk', 3 => 'walk', 4 => 'rest_park', 5 => 'walk', 6 => 'walk', 7 => 'walk' },
    '乐晴-换装3' => { 1 => 'walk' },
    '乐晴-蕾克' => { 0 => 'walk' },
    '乐晴-辉团特殊互动' => { 0 => 'rest_companion' }
  }.freeze
  ACTION_FILES = (ACTION_MAP.values.flat_map(&:values).uniq - ['walk']).freeze
  MAX_JSON = 2 * 1024 * 1024
  MAX_PNG = 12 * 1024 * 1024
  MAX_MOD_AUDIO = 32 * 1024 * 1024
  BALLROOM_MAPS = [20, 133, 157].freeze
  BALLROOM_BGM = "Audio/BGM/adventurers  \u5bb6"
  @mods = {}
  @visuals_suspended = false

  # The bundled mkxp-z Ruby does not expose its JSON extension to game scripts.
  # Strict, bounded, dependency-free JSON reader. No eval or object construction.
  class DataJSON
    def initialize(source)
      @source = source
      @pos = 0
      raise 'invalid UTF-8' unless @source.valid_encoding?
    end

    def parse
      result = value(0)
      whitespace
      raise 'trailing JSON data' unless @pos == @source.bytesize
      result
    end

    def peek
      @source.getbyte(@pos)
    end

    def whitespace
      @pos += 1 while [9, 10, 13, 32].include?(peek)
    end

    def expect(byte)
      raise "invalid JSON near byte #{@pos}" unless peek == byte
      @pos += 1
    end

    def value(depth)
      raise 'JSON nesting too deep' if depth > 32
      whitespace
      case peek
      when 34 then string
      when 123 then object(depth + 1)
      when 91 then array(depth + 1)
      when 116 then literal('true', true)
      when 102 then literal('false', false)
      when 110 then literal('null', nil)
      when 45, 48..57 then number
      else raise "invalid JSON value near byte #{@pos}"
      end
    end

    def literal(text, result)
      raise 'invalid JSON literal' unless @source.byteslice(@pos, text.bytesize) == text
      @pos += text.bytesize
      result
    end

    def object(depth)
      result = {}
      expect(123)
      whitespace
      if peek == 125
        @pos += 1
        return result
      end
      loop do
        whitespace
        key = string
        raise 'duplicate JSON key' if result.key?(key)
        whitespace
        expect(58)
        result[key] = value(depth)
        whitespace
        break if peek == 125
        expect(44)
      end
      expect(125)
      result
    end

    def array(depth)
      result = []
      expect(91)
      whitespace
      if peek == 93
        @pos += 1
        return result
      end
      loop do
        result << value(depth)
        whitespace
        break if peek == 93
        expect(44)
      end
      expect(93)
      result
    end

    def string
      expect(34)
      output = ''.b
      loop do
        byte = peek
        raise 'unterminated JSON string' if byte.nil?
        @pos += 1
        return output.force_encoding('UTF-8') if byte == 34
        raise 'unescaped JSON control character' if byte < 32
        if byte != 92
          output << byte
          next
        end
        esc = peek
        @pos += 1
        case esc
        when 34, 47, 92 then output << esc
        when 98 then output << 8
        when 102 then output << 12
        when 110 then output << 10
        when 114 then output << 13
        when 116 then output << 9
        when 117
          cp = hex4
          if (0xD800..0xDBFF).include?(cp)
            expect(92)
            expect(117)
            low = hex4
            raise 'invalid JSON surrogate pair' unless (0xDC00..0xDFFF).include?(low)
            cp = 0x10000 + ((cp - 0xD800) << 10) + low - 0xDC00
          elsif (0xDC00..0xDFFF).include?(cp)
            raise 'unexpected JSON low surrogate'
          end
          output << [cp].pack('U').b
        else raise 'invalid JSON escape'
        end
      end
    end

    def hex4
      text = @source.byteslice(@pos, 4)
      raise 'invalid JSON Unicode escape' unless text && text.match?(/\A[0-9a-fA-F]{4}\z/)
      @pos += 4
      text.to_i(16)
    end

    def number
      start = @pos
      while (b = peek) && ((48..57).include?(b) || [43, 45, 46, 69, 101].include?(b))
        @pos += 1
      end
      text = @source.byteslice(start, @pos - start)
      raise 'invalid JSON number' unless text.length <= 64 && text.match?(/\A-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?\z/)
      text.match?(/[.eE]/) ? Float(text) : Integer(text, 10)
    end
  end

  class << self
    attr_reader :mods

    def log(message)
      if defined?(CradleDiagnostic)
        CradleDiagnostic.log("mods: #{message}")
      elsif defined?(System)
        System.puts("mods: #{message}")
      end
    rescue StandardError
      nil
    end

    def locale
      File.basename(Dir.pwd).downcase == 'zh_cn' ? 'zh_cn' : 'en_us'
    end

    def root
      edition = File.basename(Dir.pwd).downcase
      File.expand_path(%w[en_us zh_cn].include?(edition) ? '../Mods' : 'Mods')
    end

    # Fixed filenames; reject escaped paths, links, and oversized inputs.
    def safe_file(folder, name, limit)
      path = File.join(folder, name)
      raise "missing #{name}" unless File.file?(path)
      real = File.realpath(path)
      prefix = File.realpath(folder).tr('\\', '/').downcase + '/'
      raise "unsafe #{name}" unless real.tr('\\', '/').downcase.start_with?(prefix)
      raise "oversized #{name}" if File.size(path) > limit
      path
    end

    def json_file(folder, name, optional = false)
      return {} if optional && !File.exist?(File.join(folder, name))
      path = safe_file(folder, name, MAX_JSON)
      result = DataJSON.new(File.binread(path).force_encoding('UTF-8').sub(/\A\uFEFF/, '')).parse
      raise "#{name} must be a JSON object" unless result.is_a?(Hash)
      result
    end

    def check_png(folder, name, width, height)
      file = safe_file(folder, name, MAX_PNG)
      header = File.binread(file, 24)
      raise "invalid PNG: #{name}" unless header && header.bytesize == 24 &&
        header.byteslice(0, 8) == "\x89PNG\r\n\x1a\n".b && header.byteslice(12, 4) == 'IHDR'
      w, h = header.byteslice(16, 8).unpack('NN')
      valid = if width && height
        w == width && h == height
      else
        w % 3 == 0 && h % 4 == 0 && (16..128).include?(w / 3) && (16..128).include?(h / 4)
      end
      raise "unexpected dimensions: #{name} (#{w}x#{h})" unless valid
      name
    end

    def identity_labels(data, key)
      labels = data.fetch(key, {})
      raise "invalid #{key}" unless labels.is_a?(Hash) && labels.all? { |id, label|
        %w[1 7].include?(id) && label.is_a?(String) && label.length.between?(1, 80)
      }
      labels
    end

    def read_mod(key, folder)
      data = json_file(folder, 'manifest.json')
      return nil if data['enabled'] == false
      id = data['armor_id']
      raise 'unsupported manifest schema' unless data['schema'] == 1
      raise 'armor_id must be in 10000..10999' unless id.is_a?(Integer) && ID_RANGE.include?(id)
      raise 'folder and manifest key must agree' unless data['key'] == key
      title = data['name']
      title = title[locale] || title['en_us'] if title.is_a?(Hash)
      desc = data['description']
      desc = desc[locale] || desc['en_us'] if desc.is_a?(Hash)
      raise 'invalid name/description' unless title.is_a?(String) && title.length.between?(1, 80) &&
        desc.is_a?(String) && desc.length <= 400
      index = data.fetch('face_index', 0)
      raise 'face_index must be 0..7' unless index.is_a?(Integer) && (0..7).include?(index)
      check_png(folder, 'walking.png', nil, nil)
      check_png(folder, 'face.png', 384, 192)
      check_png(folder, 'status.png', 667, 487)
      companion_face = data['companion_face'] == true
      custom_icon = data['custom_icon'] == true
      herb_flasks = data['herb_flasks'] == true
      action_sprites = data['action_sprites'] == true
      standing_player_actions = data['standing_player_actions'] == true
      ballroom_theme = data['ashen_ballroom_theme'] == true
      check_png(folder, 'companion-face.png', 384, 192) if companion_face
      check_png(folder, 'icon.png', 24, 24) if custom_icon
      %w[flask-hp.png flask-mp.png].each { |file| check_png(folder, file, 24, 24) } if herb_flasks
      ACTION_FILES.each { |file| check_png(folder, "action-#{file}.png", nil, nil) } if action_sprites
      if ballroom_theme
        begin
          safe_file(folder, 'ballroom-theme.mp3', MAX_MOD_AUDIO)
        rescue StandardError => e
          log("#{key}: custom ballroom theme disabled: #{e.message}")
          ballroom_theme = false
        end
      end
      dialogue = json_file(folder, "dialogue.#{locale}.json", true)
      raise 'dialogue entries must be literal strings' unless dialogue.all? { |a, b|
        a.is_a?(String) && b.is_a?(String) && a.length <= 2000 && b.length <= 2000
      }
      { id: id, key: key, title: title, desc: desc, face_index: index, dialogue: dialogue,
        actor_names: identity_labels(data, 'actor_names'), class_names: identity_labels(data, 'class_names'),
        companion_face: companion_face, custom_icon: custom_icon,
        silent_protagonist: data['silent_protagonist'] == true, herb_flasks: herb_flasks,
        ballroom_theme: ballroom_theme, action_sprites: action_sprites,
        standing_player_actions: standing_player_actions, standing_alias: "$CMOD_stand_#{id}",
        action_aliases: ACTION_FILES.each_with_object({}) { |kind, names| names[kind] = "$CMOD_action_#{id}_#{kind}" } }
    end

    def virtual_path(mod, file)
      "#{NAMESPACE}/#{mod[:key]}/#{file}"
    end

    def register_outfit(mod)
      # Native cosmetic template: stock Huayue Uniform, no attributes or features.
      template = $data_armors[202]
      raise 'native outfit template unavailable' unless template.is_a?(RPG::Armor)
      raise 'armor id collision' if $data_armors[mod[:id]]
      item = Marshal.load(Marshal.dump(template))
      item.id = mod[:id]
      item.name = mod[:title]
      item.description = mod[:desc]
      item.note = "<equip type: 10>\r\n"
      item.etype_id = 10
      item.params = Array.new(8, 0)
      item.features = []
      item.price = 0
      item.icon_index = mod[:custom_icon] ? MOD_ICON_BASE + mod[:id] - ID_RANGE.begin : 170
      # Avoid copied, already-cached note data if another load hook ran first.
      [:@custom_etype_checked, :@etype_ids, :@ex_character, :@ex_face].each do |v|
        item.remove_instance_variable(v) if item.instance_variable_defined?(v)
      end
      $data_armors[mod[:id]] = item
      @mods[mod[:id]] = mod
      log("registered #{mod[:key]} as armor #{mod[:id]} (Outerwear)")
    end

    def load_outfits
      @mods = {}
      return unless File.directory?(root)
      return log('mkxp-z mount API unavailable; mods disabled') unless
        defined?(System) && System.respond_to?(:mount)
      candidates = []
      base = File.realpath(root).tr('\\', '/').downcase + '/'
      Dir.children(root).sort.each do |key|
        next unless key.match?(/\A[a-z][a-z0-9_-]{0,47}\z/)
        folder = File.join(root, key)
        next unless File.directory?(folder) && File.file?(File.join(folder, 'manifest.json'))
        begin
          raise 'unsafe mod folder' unless File.realpath(folder).tr('\\', '/').downcase.start_with?(base)
          mod = read_mod(key, folder)
          candidates << mod if mod
        rescue StandardError => e
          log("skipped #{key}: #{e.class}: #{e.message}")
        end
      end
      return if candidates.empty?
      # Namespaced mount: mod files cannot shadow stock Graphics/ or Data/.
      System.mount(root, NAMESPACE, true)
      candidates.each do |mod|
        begin
          # Decode the actual bitmaps before accepting the mod, not just PNG headers.
          assets = %w[walking.png face.png status.png]
          assets << 'companion-face.png' if mod[:companion_face]
          assets << 'icon.png' if mod[:custom_icon]
          assets.concat(%w[flask-hp.png flask-mp.png]) if mod[:herb_flasks]
          assets.concat(ACTION_FILES.map { |file| "action-#{file}.png" }) if mod[:action_sprites]
          assets.each do |file|
            bmp = Bitmap.new(virtual_path(mod, file))
            bmp.dispose
          end
          register_outfit(mod)
        rescue StandardError => e
          log("skipped #{mod[:key]}: #{e.class}: #{e.message}")
        end
      end
    rescue StandardError => e
      log("loader disabled: #{e.class}: #{e.message}")
    end

    def actor_from(actors)
      entries = actors && actors.instance_variable_get(:@data)
      entries && entries[ACTOR_ID]
    end

    def active_for(actor)
      return nil if @visuals_suspended || @mods.empty? || !actor || actor.id != ACTOR_ID
      return nil unless actor.instance_variable_get(:@equips)
      item = actor.equips.find { |obj| obj && obj.is_a?(RPG::Armor) && @mods.key?(obj.id) }
      item && @mods[item.id]
    end

    def active
      return nil if @mods.empty? || @visuals_suspended
      active_for(actor_from($game_actors))
    end

    def walking_name(mod)
      "$CMOD_#{mod[:id]}"
    end

    def action_kind(name, index)
      variants = ACTION_MAP[name]
      variants && variants[index]
    end

    def standing_action_kind(name, index)
      known = action_kind(name, index)
      return known if known
      return nil unless name.is_a?(String) && name.start_with?(PLAYER_GRAPHIC, '$乐晴')
      # Preserve intentional shadow/monster forms and non-player graphics even
      # when a source sheet's name happens to contain the protagonist's name.
      return nil if name == '乐晴-个别死相' || (name == '乐晴3' && [6, 7].include?(index)) ||
        name.include?('NPC') || name.include?('敌人') || name.include?('娃娃')
      'stand'
    end

    def player_action_name(player, name, index)
      kind = standing_action_kind(name, index)
      return nil unless kind && $game_party && !@mods.empty? && !@visuals_suspended
      mod = active_for(player.actor)
      return nil unless mod
      if mod[:standing_player_actions]
        return kind == 'walk' ? walking_name(mod) : mod[:standing_alias]
      end
      kind = action_kind(name, index)
      return nil unless kind && mod[:action_sprites]
      kind == 'walk' ? walking_name(mod) : mod[:action_aliases][kind]
    end

    def face_name(mod)
      "CMOD_face_#{mod[:id]}"
    end

    def companion_face_name(mod)
      "CMOD_companion_face_#{mod[:id]}"
    end

    def companion_face?(name)
      name.is_a?(String) && (name == COMPANION_FACE || name.match?(/\ACMOD_companion_face_\d+\z/))
    end

    def identity_label(actor, field)
      mod = active
      mod && actor && mod[field] && mod[field][actor.id.to_s]
    end

    def flask_mod(item = nil)
      return nil if item && ![1, 2].include?(item.id)
      mod = active
      mod if mod && mod[:herb_flasks]
    end

    # Keep RPG::BGM.last and event commands on the native track name. Only the
    # low-level file request changes, so battle music and scripted fades work.
    def ballroom_source?(name)
      name == BALLROOM_BGM || name == BALLROOM_BGM + '.ogg' || name == BALLROOM_BGM + '.mp3' || name == BALLROOM_BGM + '.wav'
    end

    def bgm_target(name)
      return name unless ballroom_source?(name) && $game_map && BALLROOM_MAPS.include?($game_map.map_id)
      mod = active
      mod && mod[:ballroom_theme] ? virtual_path(mod, 'ballroom-theme.mp3') : name
    end

    def remember_bgm(args, actual)
      @ballroom_request = ballroom_source?(args[0]) ? args.dup : nil
      @ballroom_actual = actual
    end

    def forget_bgm
      @ballroom_request = @ballroom_actual = nil
    end

    def sync_ballroom_bgm
      return unless @ballroom_request
      target = bgm_target(@ballroom_request[0])
      return if target == @ballroom_actual
      args = @ballroom_request.dup
      # Switching arrangements is a new track, not a seek into an unrelated file.
      args[3] = 0 if args.length >= 4
      Audio.bgm_play(*args)
    rescue StandardError => e
      log("ballroom music change failed: #{e.class}: #{e.message}")
    end

    def icon_mod(index)
      return nil unless index.is_a?(Integer) && (MOD_ICON_BASE...(MOD_ICON_BASE + ID_RANGE.size)).include?(index)
      mod = @mods[ID_RANGE.begin + index - MOD_ICON_BASE]
      mod if mod && mod[:custom_icon]
    end

    def player_face?(name)
      name.is_a?(String) && (name.start_with?(PLAYER_GRAPHIC) || name.match?(/\ACMOD_face_\d+\z/))
    end

    def mod_for_asset(name, prefix)
      match = name.is_a?(String) && name.match(prefix)
      match ? @mods[match[1].to_i] : nil
    end

    def with_stock_visuals
      previous = @visuals_suspended
      @visuals_suspended = true
      yield
    ensure
      @visuals_suspended = previous
    end

    def identities
      @mods.transform_values { |mod| mod[:key] }
    end

    def known_id?(id)
      id.is_a?(Integer) && ID_RANGE.include?(id)
    end

    # Save compatibility: purge only removed/identity-conflicting reserved outfit IDs,
    # before Cradle's own deserialization hooks examine inventories or equipment.
    def sanitize(contents)
      return false unless contents.is_a?(Hash)
      system = contents[:system]
      old = system && system.instance_variable_get(:@cradle_mod_ids)
      old = {} unless old.is_a?(Hash)
      missing = lambda { |id| known_id?(id) &&
        (!@mods.key?(id) || (old.key?(id) && old[id] != @mods[id][:key])) }
      changed = false
      [contents[:party], contents[:storehouse]].compact.each do |container|
        armors = container.instance_variable_get(:@armors)
        if armors.is_a?(Hash)
          count = armors.size
          armors.delete_if { |id, _| missing.call(id) }
          changed ||= count != armors.size
        end
        new_items = container.instance_variable_get(:@new_items)
        if new_items.is_a?(Array)
          new_items.delete_if { |entry| entry.is_a?(Array) && missing_ref?(entry[1], missing) }
        end
        if defined?(CradleItemSort)
          changed = CradleItemSort.strip_missing_mods(container, missing) || changed
        end
      end
      actors = contents[:actors] && contents[:actors].instance_variable_get(:@data)
      if actors.is_a?(Array)
        actors.compact.each do |actor|
          refs = actor.instance_variable_get(:@equips)
          next unless refs.is_a?(Array)
          refs.each do |ref|
            next unless missing_ref?(ref, missing)
            ref.object = nil
            changed = true
          end
        end
      end
      grants = system && system.instance_variable_get(:@cradle_mod_grants)
      grants.delete_if { |id, _| missing.call(id) } if grants.is_a?(Hash)
      changed
    end

    def missing_ref?(ref, missing)
      ref && ref.is_a?(Game_BaseItem) && ref.is_armor? &&
        missing.call(ref.instance_variable_get(:@item_id))
    end

    def grant_outfits
      return if @mods.empty? || !$game_party || !$game_system
      grants = $game_system.instance_variable_get(:@cradle_mod_grants)
      grants = {} unless grants.is_a?(Hash)
      actor = actor_from($game_actors)
      @mods.each do |id, mod|
        next if grants[id] == mod[:key]
        item = $data_armors[id]
        in_store = defined?($game_storehouse) && $game_storehouse &&
          $game_storehouse.item_number(item) > 0
        if $game_party.item_number(item) == 0 && !in_store &&
            !(actor && actor.equips.include?(item))
          # Use the game's normal inventory implementation; no equip or stat changes.
          $game_party.gain_item(item, 1)
        end
        grants[id] = mod[:key]
      end
      $game_system.instance_variable_set(:@cradle_mod_grants, grants)
      $game_system.instance_variable_set(:@cradle_mod_ids, identities)
    end

    def refresh_after_load
      $game_player.refresh if $game_player
    end
  end

  module Database
    def load_normal_database
      super
      CradleMods.load_outfits
    end

    def setup_new_game
      result = super
      CradleMods.grant_outfits
      result
    end

    def extract_save_contents(contents)
      changed = CradleMods.sanitize(contents)
      result = super
      CradleMods.grant_outfits
      # Raw player graphic is persisted by RGSS; restore it on load if necessary.
      raw = $game_player && $game_player.instance_variable_get(:@character_name)
      if changed || CradleMods.active || (raw.is_a?(String) && raw.start_with?('$CMOD_'))
        CradleMods.refresh_after_load
      end
      result
    end

    def make_save_header
      # Headers must remain readable with a mod disabled or removed.
      CradleMods.with_stock_visuals { super }
    end

    def make_save_header2
      # Cradle's preview-enabled save format uses this separate header method.
      CradleMods.with_stock_visuals { super }
    end
  end

  module ActorAppearance
    def change_equip(*args)
      result = super
      CradleMods.sync_ballroom_bgm if id == CradleMods::ACTOR_ID
      result
    end

    def force_change_equip(*args)
      result = super
      CradleMods.sync_ballroom_bgm if id == CradleMods::ACTOR_ID
      result
    end

    def name
      CradleMods.identity_label(self, :actor_names) || super
    end

    def character_name
      original = super
      mod = CradleMods.active_for(self)
      if mod && (mod[:action_sprites] || mod[:standing_player_actions])
        kind = mod[:standing_player_actions] ? CradleMods.standing_action_kind(original, @character_index) : CradleMods.action_kind(original, @character_index)
        # A native actor graphic change may be an action (e.g. injury), not
        # a costume. Leave the raw graphic intact for the player's view hook.
        return original if kind && kind != 'walk'
        return original if mod[:standing_player_actions] && !kind
      end
      # Do not replace scripted temporary graphics (soul/orb, cutscenes, etc.).
      mod && original.is_a?(String) && original.start_with?(CradleMods::PLAYER_GRAPHIC) ?
        CradleMods.walking_name(mod) : original
    end

    def character_index
      original = super
      return original unless CradleMods.active_for(self)
      name = character_name
      name.is_a?(String) && name.start_with?('$CMOD_') ? 0 : original
    end

    def face_name
      original = super
      if id == CradleMods::COMPANION_ID
        mod = CradleMods.active
        return CradleMods.companion_face_name(mod) if mod && mod[:companion_face] && CradleMods.companion_face?(original)
      end
      mod = CradleMods.active_for(self)
      mod ? CradleMods.face_name(mod) : original
    end

    def face_index
      original = super
      if id == CradleMods::COMPANION_ID
        mod = CradleMods.active
        return 0 if mod && mod[:companion_face] && CradleMods.companion_face?(face_name)
      end
      mod = CradleMods.active_for(self)
      mod ? mod[:face_index] : original
    end
  end

  module PlayerActionAppearance
    def character_name
      stock = super
      CradleMods.player_action_name(self, stock, @character_index) || stock
    end

    def character_index
      stock = super
      CradleMods.player_action_name(self, @character_name, stock) ? 0 : stock
    end
  end

  module ModCache
    def system(filename)
      stock = super
      return stock unless filename.is_a?(String) && filename.casecmp('Iconset').zero?
      mod = CradleMods.flask_mod
      return stock unless mod
      # A separate, cached atlas preserves all native icon IDs and works for
      # HUDs that blit the Iconset directly rather than using draw_icon.
      @cache ||= {}
      key = [CradleMods::NAMESPACE, mod[:id], :flask_iconset]
      unless include?(key)
        atlas = Bitmap.new(stock.width, stock.height)
        atlas.blt(0, 0, stock, stock.rect)
        [944, 945].zip(%w[flask-hp.png flask-mp.png]).each do |index, file|
          x, y = index % 16 * 24, index / 16 * 24
          atlas.clear_rect(x, y, 24, 24)
          bmp = load_bitmap('', CradleMods.virtual_path(mod, file))
          atlas.blt(x, y, bmp, Rect.new(0, 0, 24, 24))
        end
        @cache[key] = atlas
      end
      @cache[key]
    end

    # Cradle's Victor sprite system adds an optional hue argument. Forward
    # stock calls unchanged and preserve hue for our mounted assets, too.
    def character(name, *args)
      if name.is_a?(String) && (match = name.match(/\A\$CMOD_stand_(\d+)\z/))
        mod = CradleMods.mods[match[1].to_i]
        if mod && mod[:standing_player_actions]
          hue = args.fetch(0, 0)
          @cache ||= {}
          key = [CradleMods::NAMESPACE, mod[:id], :standing, hue]
          unless include?(key)
            # Reuse the exact center (idle) column of the original walking
            # sprite. Native step-animation commands cannot make it walk in place.
            source = load_bitmap('', CradleMods.virtual_path(mod, 'walking.png'), hue)
            width = source.width / 3
            bitmap = Bitmap.new(source.width, source.height)
            3.times { |column| bitmap.blt(column * width, 0, source, Rect.new(width, 0, width, source.height)) }
            @cache[key] = bitmap
          end
          return @cache[key]
        end
        name = "$CMOD_#{match[1]}"
      end
      if name.is_a?(String) && (match = name.match(/\A\$CMOD_action_(\d+)_([a-z_]+)\z/))
        mod = CradleMods.mods[match[1].to_i]
        kind = match[2]
        if mod && mod[:action_sprites] && CradleMods::ACTION_FILES.include?(kind)
          return load_bitmap('', CradleMods.virtual_path(mod, "action-#{kind}.png"), args.fetch(0, 0))
        end
        # Action aliases are presentation-only, but fail safely if a mod is removed.
        name = "$CMOD_#{match[1]}"
      end
      if name.is_a?(String) && name.match?(/\A\$CMOD_\d+\z/)
        mod = CradleMods.mod_for_asset(name, /\A\$CMOD_(\d+)\z/)
        hue = args.fetch(0, 0)
        return load_bitmap('', CradleMods.virtual_path(mod, 'walking.png'), hue) if mod
        # A stale graphic in a save can still be rendered after deleting a mod.
        @cache ||= {}
        key = ['$CMOD_stock_fallback', hue]
        unless include?(key)
          source = super(CradleMods::PLAYER_GRAPHIC, *args)
          bitmap = Bitmap.new(96, 208)
          bitmap.blt(0, 0, source, Rect.new(0, 0, 96, 208))
          @cache[key] = bitmap
        end
        return @cache[key]
      end
      super
    end

    def face(name)
      # The stock map HUD explicitly treats a missing small portrait as nil
      # and scales the corresponding full-face cell. Avoid its known missing
      # file exception for our aliases; the rendered fallback stays identical.
      return nil if name.is_a?(String) && name.match?(/\ACMOD_(?:companion_)?face_\d+_s\z/)
      companion = CradleMods.mod_for_asset(name, /\ACMOD_companion_face_(\d+)\z/)
      return load_bitmap('', CradleMods.virtual_path(companion, 'companion-face.png')) if companion && companion[:companion_face]
      return super(CradleMods::COMPANION_FACE) if name.is_a?(String) && name.match?(/\ACMOD_companion_face_\d+\z/)
      mod = CradleMods.mod_for_asset(name, /\ACMOD_face_(\d+)\z/)
      return load_bitmap('', CradleMods.virtual_path(mod, 'face.png')) if mod
      # Cradle's HUD already handles a missing _s thumbnail and scales the face.
      return super(CradleMods::PLAYER_FACE) if name.is_a?(String) &&
        name.match?(/\ACMOD_face_\d+\z/)
      super
    end
  end

  module FlaskPresentation
    def name
      return super unless CradleMods.flask_mod(self)
      id == 1 ? 'Herb Flask' : 'Herb Flask M'
    end

    def description
      original = super
      return original unless CradleMods.flask_mod(self) && original.is_a?(String)
      # Only replace the flavor text; keep native recovery values, upgrades,
      # restrictions and Flowerbed refill instructions.
      if CradleMods.locale == 'en_us'
        original.sub(/\APearlescent flask[^\r\n]*\r?\nMixed with embryos of unknown origin\./,
          id == 1 ? 'A flask of restorative herbal medicine.' : 'A flask of restorative herbal essence.')
      else
        original.sub(/\A[^\r\n]*(?=\r?\n)/, id == 1 ? "\u88c5\u6ee1\u836f\u8349\u836f\u6db2\u7684\u5c0f\u74f6\uff0c\u63a5\u89e6\u82b1\u7bee\u7684\u529b\u91cf\u540e\u53ef\u8865\u5145\u3002" : "\u88c5\u6ee1\u84dd\u8272\u836f\u8349\u836f\u6db2\u7684\u5c0f\u74f6\uff0c\u63a5\u89e6\u82b1\u7bee\u7684\u529b\u91cf\u540e\u53ef\u8865\u5145\u3002")
      end
    end
  end

  module BallroomAudio
    def bgm_play(*args)
      target = CradleMods.bgm_target(args[0])
      if target != args[0]
        playback = args.dup
        playback[0] = target
        begin
          result = super(*playback)
        rescue StandardError => e
          CradleMods.log("custom BGM unavailable; using stock: #{e.class}: #{e.message}")
          target = args[0]
          result = super(*args)
        end
      else
        result = super(*args)
      end
      CradleMods.remember_bgm(args, target)
      result
    end

    def bgm_stop(*args)
      CradleMods.forget_bgm
      super
    end

    def bgm_fade(*args)
      CradleMods.forget_bgm
      super
    end
  end

  module BallroomMap
    def setup(*args)
      result = super
      CradleMods.sync_ballroom_bgm
      result
    end
  end

  module WindowPresentation
    # Cosmetic class names only: never change class_id or RPG::Class objects.
    def draw_actor_class(actor, x, y, width = 112)
      label = CradleMods.identity_label(actor, :class_names)
      return super unless label
      change_color(normal_color)
      draw_text(x, y, width, line_height, label)
    end

    def draw_icon(icon_index, x, y, enabled = true)
      mod = CradleMods.icon_mod(icon_index)
      return super unless mod
      alpha = enabled ? 255 : translucent_alpha
      if defined?(Yami::BORDER_ICON)
        border = Yami::BORDER_ICON
        atlas = Cache.system('Iconset')
        contents.blt(x, y, atlas, Rect.new(border % 16 * 24, border / 16 * 24, 24, 24), alpha)
      end
      bitmap = Cache.load_bitmap('', CradleMods.virtual_path(mod, 'icon.png'))
      contents.blt(x, y, bitmap, Rect.new(0, 0, 24, 24), alpha)
    end
  end

  module InterpreterIdentity
    # Actor-name conditions are gameplay, not presentation. Preserve the real
    # saved name when native event branch conditions compare it.
    def command_111
      if @params && @params[0] == 4 && @params[2] == 1 && [CradleMods::ACTOR_ID, CradleMods::COMPANION_ID].include?(@params[1])
        CradleMods.with_stock_visuals { super }
      else
        super
      end
    end
  end

  module StatusPicture
    def refresh
      result = super
      mod = CradleMods.active_for(@actor)
      if mod && @m5_20150614_image && !@m5_20150614_image.disposed?
        @m5_20150614_image.bitmap = Cache.load_bitmap('', CradleMods.virtual_path(mod, 'status.png'))
      end
      result
    end
  end

  module MessageAppearance
    def face_name
      original = super
      mod = CradleMods.active
      return CradleMods.companion_face_name(mod) if mod && mod[:companion_face] && CradleMods.companion_face?(original)
      mod && CradleMods.player_face?(original) ? CradleMods.face_name(mod) : original
    end

    def face_index
      original = super
      mod = CradleMods.active
      return 0 if mod && mod[:companion_face] && CradleMods.companion_face?(@face_name)
      mod && CradleMods.player_face?(@face_name) ? mod[:face_index] : original
    end

    def add(text)
      mod = CradleMods.active
      # Ordinary message text only: never touches choices, branches, input,
      # event commands, or dialogue spoken by an unidentified/NPC speaker.
      if mod && CradleMods.player_face?(@face_name)
        if mod[:silent_protagonist] && text.is_a?(String)
          # Keep the native pause/delay/auto-advance controls, but no speech.
          # A multi-line message gets one ellipsis, not a paragraph of them.
          controls = text.scan(/\\[!.|^]/).join
          return super("...#{controls}") if @texts.empty?
          @texts[-1] += controls unless controls.empty?
          return nil
        end
        text = mod[:dialogue].fetch(text, text)
      end
      super(text)
    end
  end

  def self.install
    DataManager.singleton_class.prepend(Database)
    Game_Actor.prepend(ActorAppearance)
    Game_Player.prepend(PlayerActionAppearance)
    RPG::Item.prepend(FlaskPresentation)
    Cache.singleton_class.prepend(ModCache)
    Audio.singleton_class.prepend(BallroomAudio)
    Game_Map.prepend(BallroomMap)
    Window_Status.prepend(StatusPicture)
    Window_Base.prepend(WindowPresentation)
    Game_Interpreter.prepend(InterpreterIdentity)
    Game_Message.prepend(MessageAppearance)
    log('data-only outfit loader installed')
  end
end

CradleMods.install
